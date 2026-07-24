import SwiftUI

struct ContentView: View {
    @ObservedObject var workspace: WorkspaceModel

    var body: some View {
        // TerminalRowView always fills the whole window. When the active
        // column has a browser window docked to it (see BrowserWindowController),
        // this window shrinks to just the terminal row's height so the real
        // browser window is visible above it; otherwise the window (and this
        // row) simply fills its normal full size.
        TerminalRowView(workspace: workspace)
            // Kept in sync with BrowserWindowController.minCollapsedHeight:
            // that controller shrinks this window down to just the terminal
            // row's height when a column is browser-docked, and if this
            // SwiftUI-enforced minimum were taller than what it asks for,
            // AppKit would refuse/clamp the requested frame — which showed
            // up as the window jumping to an unexpected position (sliding
            // off the bottom of the screen) rather than a clean, predictable
            // shrink.
            .frame(minWidth: 900, minHeight: BrowserWindowController.minCollapsedHeight)
            .background(WindowAccessor { window in
                workspace.attachWindow(window)
            })
    }
}
