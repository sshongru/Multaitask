import AppKit

/// Positions, resizes, and raises a real browser window (Chrome or Edge) so
/// it appears "docked" above the terminal row whenever the column it's
/// assigned to is active.
///
/// While a column is docked, our own app window is shrunk (from the top,
/// keeping the bottom edge fixed) down to just the terminal row's height,
/// vacating the screen space above it for the real browser window to occupy.
/// That means the docked window is never actually overlapped by our own
/// window, so it stays visible even while our app (and the terminal) has
/// keyboard focus — no z-order fight, no private APIs. See BrowserScripting
/// for the underlying AppleScript calls.
@MainActor
final class BrowserWindowController {
    private weak var window: NSWindow?
    private weak var workspace: WorkspaceModel?
    private var observers: [NSObjectProtocol] = []

    private var isCollapsed = false
    private var collapsedAmount: CGFloat = 0
    // Set while *we* are the ones calling window.setFrame, so the
    // didMove/didResize observers below don't treat our own programmatic
    // resize as a user-driven move and re-enter repositioning — without this
    // guard, an animated setFrame fires didResizeNotification many times
    // (once per animation frame), each spawning another reposition-and-
    // reactivate round trip: a storm of redundant AppleScript calls that's
    // both sluggish and repeatedly steals focus back from the terminal.
    private var isApplyingProgrammaticFrame = false
    private var inFlightTask: Task<Void, Never>?
    private var pendingRepositionTask: Task<Void, Never>?

    // How much of the window's current height to hand over to the docked
    // browser on first collapse. There's no user-adjustable split anymore
    // (no internal browser/divider) — this is just a reasonable starting
    // point; the user can freely resize the (now much smaller) app window
    // afterward by dragging its edge, and the docked window's bounds follow
    // along automatically (see handleUserDrivenFrameChange).
    private static let defaultCollapseFraction: CGFloat = 0.5

    // Must be >= ContentView's own `.frame(minHeight:)` (which it reads from
    // this constant directly) — if SwiftUI's enforced window minimum were
    // ever taller than what we ask AppKit to shrink to here, setFrame's
    // request becomes impossible to satisfy exactly, and AppKit resolves
    // that conflict by relocating the window rather than cleanly clamping
    // its size, which showed up as the window jumping to an unexpected
    // (visually "off the bottom of the screen") position.
    static let minCollapsedHeight: CGFloat = 220

    func attach(window: NSWindow, workspace: WorkspaceModel) {
        self.window = window
        self.workspace = workspace
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = [
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handleUserDrivenFrameChange() }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handleUserDrivenFrameChange() }
            }
        ]
    }

    /// Shrinks the window (if not already shrunk) then docks `ref` into the
    /// vacated rect above it, raising and activating the browser.
    func collapseAndPresent(ref: ExternalBrowserWindowRef, onFailure: @escaping () -> Void) {
        collapseIfNeeded()
        dock(ref: ref, activate: true, onFailure: onFailure)
    }

    /// Grows the window back to full height — call when switching to a
    /// column that has no browser window docked to it.
    func restoreFullHeightIfNeeded() {
        guard isCollapsed, let window else { return }
        let frame = window.frame
        let restored = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + collapsedAmount)
        setFrameProgrammatically(restored)
        isCollapsed = false
        collapsedAmount = 0
    }

    /// Only keeps the docked window's bounds in sync after a real user-driven
    /// move/resize of our app window — deliberately does *not* re-raise/
    /// activate the browser, so dragging our window around doesn't repeatedly
    /// steal focus away from whatever you're doing.
    ///
    /// Debounced: a live window drag fires didResizeNotification continuously
    /// (many times per second), and each call to repositionActiveExternalWindowIfNeeded
    /// makes a *synchronous, blocking* AppleScript round-trip. Task
    /// cancellation is only cooperative — it can't interrupt a blocking
    /// AppleScript call already in flight — so calling this on every single
    /// notification floods the system with overlapping blocking calls during
    /// a drag, which is exactly what showed up as sluggishness after
    /// resizing. Instead, only actually reposition once resize/move activity
    /// has paused for a moment.
    private func handleUserDrivenFrameChange() {
        guard !isApplyingProgrammaticFrame else { return }
        pendingRepositionTask?.cancel()
        pendingRepositionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.repositionActiveExternalWindowIfNeeded()
        }
    }

    /// Re-syncs the active column's docked window bounds, e.g. after the
    /// divider drag settles and the strip's rect has changed. Does not
    /// raise/activate the browser — just keeps its position/size correct.
    func repositionActiveExternalWindowIfNeeded() {
        guard let workspace, let column = workspace.activeColumn,
              let ref = column.externalBrowserWindow else { return }
        dock(ref: ref, activate: false) { [weak workspace] in
            workspace?.handleBrowserWindowFailure(columnID: column.id, ref: ref)
        }
    }

    private func dock(ref: ExternalBrowserWindowRef, activate: Bool, onFailure: @escaping () -> Void) {
        guard let rect = targetDockRect() else {
            onFailure()
            return
        }
        inFlightTask?.cancel()
        inFlightTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try BrowserScripting.setBounds(app: ref.app, windowID: ref.windowID, rect: rect)
                if activate {
                    try BrowserScripting.raiseAndActivate(app: ref.app, windowID: ref.windowID)
                    // The browser only actually moves above other apps'
                    // windows in the global z-order while it's the active
                    // app, so we do need to activate it for a moment to
                    // raise it. But our own window is collapsed and no
                    // longer overlaps the docked rect, so visibility from
                    // here on doesn't depend on which app is active —
                    // reclaim keyboard focus for ourselves immediately
                    // after, so the terminal stays typable without the user
                    // needing to click back in.
                    await MainActor.run { [weak self] in self?.reclaimFocus() }
                }
            } catch {
                await MainActor.run { onFailure() }
            }
        }
    }

    private func reclaimFocus() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func collapseIfNeeded() {
        guard !isCollapsed, let window else { return }
        let frame = window.frame
        let contentRect = window.contentLayoutRect
        collapsedAmount = contentRect.height * Self.defaultCollapseFraction
        let shrunkHeight = max(frame.height - collapsedAmount, Self.minCollapsedHeight)
        let shrunk = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: shrunkHeight)
        setFrameProgrammatically(shrunk)
        isCollapsed = true
    }

    private func setFrameProgrammatically(_ frame: CGRect) {
        isApplyingProgrammaticFrame = true
        window?.setFrame(frame, display: true, animate: false)
        DispatchQueue.main.async { [weak self] in
            self?.isApplyingProgrammaticFrame = false
        }
    }

    /// The rect (top-left-origin screen coordinates) the docked window
    /// should occupy right now: full-width-of-our-window, spanning from the
    /// top of the screen's usable area down to wherever our (collapsed)
    /// window currently begins — i.e. exactly the space vacated above the
    /// terminal, regardless of where on screen our window happens to sit or
    /// how tall browserHeightFraction made the collapse. Derived fresh from
    /// the *current* window frame each call, so it stays correct if the
    /// user drags/resizes the shrunk window around.
    ///
    /// `dock(ref:...)` — the only caller of this — is only ever reached once
    /// our window is already collapsed (collapseAndPresent collapses before
    /// docking; repositionActiveExternalWindowIfNeeded only fires for a
    /// column that's already externally docked, which implies a prior
    /// collapse), so this assumes `isCollapsed` rather than branching on it.
    private func targetDockRect() -> CGRect? {
        guard let window else { return nil }
        let frame = window.frame
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return nil }

        // Bottom-left-origin (AppKit/screen) coordinates: from the top of
        // this screen's usable area (below the menu bar) down to the top
        // edge of our window.
        let usableTop = screen.visibleFrame.maxY
        let bottom = frame.maxY
        let bottomOriginRect = CGRect(x: frame.minX, y: bottom, width: frame.width, height: max(usableTop - bottom, 0))

        // AppleScript/Chromium's `bounds` property uses a top-left-origin
        // global coordinate space anchored to the *primary* (menu-bar)
        // display, regardless of which physical screen the window is
        // actually on — so the flip below intentionally always uses the
        // primary screen's height, not `screen`'s.
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? frame.maxY
        let topLeftY = primaryScreenHeight - bottomOriginRect.maxY
        return CGRect(x: bottomOriginRect.minX, y: topLeftY, width: bottomOriginRect.width, height: bottomOriginRect.height)
    }
}
