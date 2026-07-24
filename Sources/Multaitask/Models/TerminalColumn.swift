import Foundation

struct ExternalBrowserWindowRef: Equatable {
    let app: BrowserApp
    let windowID: Int
    let title: String
}

struct TerminalColumn: Identifiable, Equatable {
    let id: UUID
    var widthFraction: CGFloat

    /// When set, a real browser window (see BrowserWindowController) is
    /// docked above this terminal whenever it's the active column.
    var externalBrowserWindow: ExternalBrowserWindowRef?

    var usesExternalBrowser: Bool { externalBrowserWindow != nil }

    /// Reported via OSC 7 shell integration (see ZshOSC7Integration) — best
    /// effort, only populated if the running shell emits it.
    var currentDirectory: String?

    /// Set when this terminal rings the bell (BEL) while it isn't the active
    /// column — a generic "something here wants attention" proxy (long
    /// build finished, prompt waiting on input, etc.), not specifically
    /// Claude-aware. Cleared as soon as the column becomes active.
    var needsAttention: Bool = false

    /// Updated whenever this column becomes the active one (see
    /// WorkspaceModel.handleActiveColumnChanged) — lets the footer show how
    /// long it's been since you last looked at this terminal.
    var lastFocusedAt: Date = Date()

    init(id: UUID = UUID(), widthFraction: CGFloat) {
        self.id = id
        self.widthFraction = widthFraction
    }
}
