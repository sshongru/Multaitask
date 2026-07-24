import AppKit
import SwiftTerm

/// A LocalProcessTerminalView that reports keyboard focus gain, so the owning
/// column can be marked "active" (which in turn switches the shared browser
/// strip to the matching tab).
final class FocusTrackingTerminalView: LocalProcessTerminalView {
    var onFocusGained: (() -> Void)?
    var onBell: (() -> Void)?

    // `becomeFirstResponder()` is only `public` (not `open`) on TerminalView, so it
    // can't be overridden from this module. Mouse clicks are the primary way focus
    // moves between panes, and `mouseDown` is `open`, so hook focus reporting there.
    override func mouseDown(with event: NSEvent) {
        onFocusGained?()
        super.mouseDown(with: event)
    }

    // Without this, the first click after another app (Chrome, once docked)
    // is active only reactivates our app and is swallowed rather than being
    // forwarded as a real click — the terminal wouldn't get first responder
    // until a *second* click, which reads as "typing doesn't work."
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    // `bell(source: Terminal)` is `open` on TerminalView (unlike the
    // TerminalViewDelegate.bell(source: TerminalView) that LocalProcessTerminalView
    // consumes internally for NSSound.beep() and doesn't forward further), so
    // this is the reliable hook for "this terminal wants attention" signals.
    override func bell(source: Terminal) {
        super.bell(source: source)
        onBell?()
    }
}
