import Foundation
import SwiftUI
import AppKit
import SwiftTerm

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var columns: [TerminalColumn] = []
    @Published var selectedTabIndex: Int = 0 {
        didSet {
            guard oldValue != selectedTabIndex else { return }
            handleActiveColumnChanged()
        }
    }

    private var browserWindowController: BrowserWindowController?

    /// Weak references to the live SwiftTerm views, keyed by column id, so a
    /// session snapshot can pull each terminal's current scrollback. Views
    /// are only otherwise owned by SwiftUI/AppKit (see TerminalRowView's
    /// ForEach), so without this WorkspaceModel has no way to reach them.
    private final class WeakTerminalBox {
        weak var view: FocusTrackingTerminalView?
        init(_ view: FocusTrackingTerminalView) { self.view = view }
    }
    private var liveTerminals: [UUID: WeakTerminalBox] = [:]

    /// Scrollback restored from disk, keyed by column id, consumed exactly
    /// once by TerminalPaneRepresentable when it spawns that column's shell.
    /// Kept off TerminalColumn itself since that struct drives SwiftUI
    /// diffing and a large string doesn't belong riding along on every
    /// mutation.
    private var pendingRestoreScrollback: [UUID: String] = [:]

    private var willTerminateObserver: NSObjectProtocol?

    static let minColumnWidthFraction: CGFloat = 0.15

    var activeColumn: TerminalColumn? {
        columns.indices.contains(selectedTabIndex) ? columns[selectedTabIndex] : nil
    }

    init(initialColumnCount: Int = 2) {
        if let saved = SessionStore.load(), !saved.terminals.isEmpty {
            for terminal in saved.terminals {
                var column = TerminalColumn(id: terminal.id, widthFraction: 0)
                column.currentDirectory = terminal.currentDirectory
                columns.append(column)
                if let scrollback = terminal.scrollback, !scrollback.isEmpty {
                    pendingRestoreScrollback[terminal.id] = scrollback
                }
            }
        } else {
            for _ in 0..<initialColumnCount {
                columns.append(TerminalColumn(widthFraction: 0))
            }
        }
        redistributeWidthsEvenly()
        willTerminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Runs synchronously on the main queue during app termination —
            // must not defer to a Task, since the process may exit before a
            // deferred task gets a chance to run.
            MainActor.assumeIsolated {
                self?.persistSession()
            }
        }
    }

    deinit {
        if let willTerminateObserver {
            NotificationCenter.default.removeObserver(willTerminateObserver)
        }
    }

    func registerLiveTerminal(_ view: FocusTrackingTerminalView, for columnID: UUID) {
        liveTerminals[columnID] = WeakTerminalBox(view)
    }

    func unregisterLiveTerminal(for columnID: UUID) {
        liveTerminals.removeValue(forKey: columnID)
    }

    func consumeRestoredScrollback(for columnID: UUID) -> String? {
        pendingRestoreScrollback.removeValue(forKey: columnID)
    }

    private func snapshotForPersistence() -> PersistedSession {
        let terminals = columns.map { column -> PersistedTerminal in
            var scrollback: String?
            if let view = liveTerminals[column.id]?.view {
                let data = view.getTerminal().getBufferAsData(kind: .normal, encoding: .utf8)
                if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    scrollback = SessionStore.truncate(scrollback: text)
                }
            }
            return PersistedTerminal(id: column.id, currentDirectory: column.currentDirectory, scrollback: scrollback)
        }
        return PersistedSession(terminals: terminals)
    }

    func persistSession() {
        SessionStore.save(snapshotForPersistence())
    }

    func addColumn() {
        let newColumn = TerminalColumn(widthFraction: 0)
        columns.append(newColumn)
        redistributeWidthsEvenly()
        selectedTabIndex = columns.count - 1
        persistSession()
    }

    func removeColumn(id: UUID) {
        guard columns.count > 1, let index = columns.firstIndex(where: { $0.id == id }) else { return }
        columns.remove(at: index)
        redistributeWidthsEvenly()
        if selectedTabIndex >= columns.count {
            selectedTabIndex = columns.count - 1
        } else if selectedTabIndex > index {
            selectedTabIndex -= 1
        }
        persistSession()
    }

    func focus(columnID: UUID) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        selectedTabIndex = index
    }

    func updateCurrentDirectory(for id: UUID, path: String) {
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return }
        columns[index].currentDirectory = path
    }

    /// Called when a terminal rings the bell. Only actually flags it if that
    /// column isn't the one currently in view.
    func markNeedsAttention(for id: UUID) {
        guard let index = columns.firstIndex(where: { $0.id == id }), index != selectedTabIndex else { return }
        columns[index].needsAttention = true
    }

    func attachWindow(_ window: NSWindow) {
        guard browserWindowController == nil else { return }
        let controller = BrowserWindowController()
        controller.attach(window: window, workspace: self)
        browserWindowController = controller
    }

    func assignBrowserWindow(columnID: UUID, app: BrowserApp, windowID: Int, title: String) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        let ref = ExternalBrowserWindowRef(app: app, windowID: windowID, title: title)
        columns[index].externalBrowserWindow = ref
        if index == selectedTabIndex {
            browserWindowController?.collapseAndPresent(ref: ref) { [weak self] in
                self?.handleBrowserWindowFailure(columnID: columnID, ref: ref)
            }
        }
    }

    func clearBrowserWindow(columnID: UUID) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        columns[index].externalBrowserWindow = nil
        if index == selectedTabIndex {
            browserWindowController?.restoreFullHeightIfNeeded()
        }
    }

    /// Called by BrowserWindowController when docking a window fails (it was
    /// closed, or the browser quit) — clears the column's assignment instead
    /// of silently leaving it stuck pointing at a dead window.
    func handleBrowserWindowFailure(columnID: UUID, ref: ExternalBrowserWindowRef) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }),
              columns[index].externalBrowserWindow == ref else { return }
        columns[index].externalBrowserWindow = nil
        if index == selectedTabIndex {
            browserWindowController?.restoreFullHeightIfNeeded()
        }
    }

    /// Focusing a docked column shrinks the window to make room for its
    /// browser (see BrowserWindowController). Deliberately does *not* grow
    /// the window back when focusing a non-docked column — leaving the
    /// window's size alone there means switching focus around a mix of
    /// docked/non-docked terminals doesn't make the window keep resizing
    /// itself. It only grows back when a docked browser is explicitly
    /// removed from the *active* column (clearBrowserWindow) or that
    /// column's docked window disappears out from under it
    /// (handleBrowserWindowFailure).
    private func handleActiveColumnChanged() {
        guard let column = activeColumn else { return }
        columns[selectedTabIndex].lastFocusedAt = Date()
        if column.needsAttention {
            columns[selectedTabIndex].needsAttention = false
        }
        if let ref = column.externalBrowserWindow {
            browserWindowController?.collapseAndPresent(ref: ref) { [weak self] in
                self?.handleBrowserWindowFailure(columnID: column.id, ref: ref)
            }
        }
    }

    private func redistributeWidthsEvenly() {
        guard !columns.isEmpty else { return }
        let even = 1.0 / CGFloat(columns.count)
        for i in columns.indices {
            columns[i].widthFraction = even
        }
    }

    /// Adjusts the widths of the two columns adjacent to divider `dividerIndex`
    /// (between columns[dividerIndex] and columns[dividerIndex + 1]) by `delta`,
    /// a fraction of total width, clamped so neither drops below the minimum.
    func adjustColumnWidths(dividerIndex: Int, delta: CGFloat) {
        guard dividerIndex >= 0, dividerIndex + 1 < columns.count else { return }
        let minWidth = Self.minColumnWidthFraction
        var left = columns[dividerIndex].widthFraction + delta
        var right = columns[dividerIndex + 1].widthFraction - delta
        guard left >= minWidth, right >= minWidth else {
            if left < minWidth {
                let deficit = minWidth - left
                left = minWidth
                right -= deficit
            } else if right < minWidth {
                let deficit = minWidth - right
                right = minWidth
                left -= deficit
            }
            guard left >= minWidth, right >= minWidth else { return }
            columns[dividerIndex].widthFraction = left
            columns[dividerIndex + 1].widthFraction = right
            return
        }
        columns[dividerIndex].widthFraction = left
        columns[dividerIndex + 1].widthFraction = right
    }
}
