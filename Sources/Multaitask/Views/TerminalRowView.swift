import SwiftUI

struct TerminalRowView: View {
    @ObservedObject var workspace: WorkspaceModel
    @State private var assigningColumnID: UUID?

    private let addButtonWidth: CGFloat = 32
    private let dividerWidth: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let dividerCount = max(workspace.columns.count - 1, 0)
            let dividerTotalWidth = CGFloat(dividerCount) * dividerWidth
            let availableWidth = max(geo.size.width - dividerTotalWidth - addButtonWidth, 0)

            HStack(spacing: 0) {
                ForEach(Array(workspace.columns.enumerated()), id: \.element.id) { index, column in
                    TerminalColumnPaneView(
                        workspace: workspace,
                        column: column,
                        isActive: column.id == workspace.activeColumn?.id,
                        onRequestAssignBrowserWindow: { assigningColumnID = column.id }
                    )
                    .frame(width: availableWidth * column.widthFraction)

                    if index < workspace.columns.count - 1 {
                        VerticalDividerView(workspace: workspace, dividerIndex: index, totalWidth: availableWidth)
                    }
                }

                addColumnButton
                    .frame(width: addButtonWidth)
            }
        }
        .sheet(isPresented: Binding(
            get: { assigningColumnID != nil },
            set: { if !$0 { assigningColumnID = nil } }
        )) {
            if let assigningColumnID {
                BrowserWindowPickerView(columnID: assigningColumnID, workspace: workspace)
            }
        }
    }

    private var addColumnButton: some View {
        Button {
            workspace.addColumn()
        } label: {
            Image(systemName: "plus")
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// Wraps a single terminal with focus affordances for a multi-column,
/// multi-tasking layout: non-active terminals get a translucent "frosted"
/// overlay (tinted amber instead if they've rung the bell since you last
/// looked, per WorkspaceModel.markNeedsAttention) and clicking one brings
/// it into focus. The terminal view itself is never wrapped in a SwiftUI
/// effect (blur/opacity/etc.) — applying `.blur()` directly to it, even at
/// radius 0, was found to interfere with scroll-wheel events reaching the
/// embedded AppKit view, so the dimmed look comes entirely from a separate
/// sibling overlay instead. Right-clicking anywhere on the pane (active or
/// dimmed) offers to assign/change/remove its paired real browser window
/// (see BrowserWindowController) — there's no embedded browser at all
/// anymore, so this context menu is the only way to manage that pairing.
private struct TerminalColumnPaneView: View {
    @ObservedObject var workspace: WorkspaceModel
    let column: TerminalColumn
    let isActive: Bool
    let onRequestAssignBrowserWindow: () -> Void

    @State private var showingCloseConfirmation = false

    private let footerHeight: CGFloat = 22

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                TerminalPaneRepresentable(columnID: column.id, workspace: workspace)

                if !isActive {
                    Rectangle()
                        .fill(.regularMaterial)
                        .overlay(column.needsAttention ? Color.orange.opacity(0.25) : Color.black.opacity(0.25))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            workspace.focus(columnID: column.id)
                        }
                }
            }

            footer
        }
        .animation(.easeInOut(duration: 0.15), value: column.needsAttention)
        .contextMenu {
            if column.usesExternalBrowser {
                Button("Change Browser Window...") {
                    onRequestAssignBrowserWindow()
                }
                Button("Remove Docked Browser") {
                    workspace.clearBrowserWindow(columnID: column.id)
                }
            } else {
                Button("Assign Browser Window...") {
                    onRequestAssignBrowserWindow()
                }
            }
        }
        .confirmationDialog(
            "Close this terminal?",
            isPresented: $showingCloseConfirmation,
            titleVisibility: .visible
        ) {
            Button("Close Terminal", role: .destructive) {
                workspace.removeColumn(id: column.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Any running process in this terminal will be terminated.")
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if column.needsAttention {
                Image(systemName: "bell.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }

            Text(displayPath(column.currentDirectory ?? ""))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)

            Spacer(minLength: 4)

            TimelineView(.periodic(from: column.lastFocusedAt, by: 30)) { context in
                Text(focusAgeLabel(now: context.date))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }

            Menu {
                Button("Close Terminal", role: .destructive) {
                    showingCloseConfirmation = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 6)
        .frame(height: footerHeight)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func focusAgeLabel(now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(column.lastFocusedAt) / 60))
        return "\(minutes)m"
    }

    private func displayPath(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
