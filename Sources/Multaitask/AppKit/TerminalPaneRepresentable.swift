import SwiftUI
import SwiftTerm

struct TerminalPaneRepresentable: NSViewRepresentable {
    let columnID: UUID
    @ObservedObject var workspace: WorkspaceModel

    func makeCoordinator() -> Coordinator {
        Coordinator(columnID: columnID, workspace: workspace)
    }

    func makeNSView(context: Context) -> FocusTrackingTerminalView {
        let view = FocusTrackingTerminalView(frame: .zero)
        view.processDelegate = context.coordinator
        view.onFocusGained = { [weak workspace] in
            workspace?.focus(columnID: columnID)
        }
        view.onBell = { [weak workspace] in
            workspace?.markNeedsAttention(for: columnID)
        }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let savedDirectory = workspace.columns.first(where: { $0.id == columnID })?.currentDirectory
        let validatedDirectory = savedDirectory.flatMap { path -> String? in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue ? path : nil
        }
        view.startProcess(
            executable: shell,
            args: ["-l"],
            environment: buildEnvironment(shell: shell),
            currentDirectory: validatedDirectory
        )
        workspace.registerLiveTerminal(view, for: columnID)

        if let scrollback = workspace.consumeRestoredScrollback(for: columnID) {
            view.feed(text: scrollback.replacingOccurrences(of: "\n", with: "\r\n"))
        }
        return view
    }

    func updateNSView(_ nsView: FocusTrackingTerminalView, context: Context) {
        // Shell process is started once in makeNSView; nothing to sync per-render.
    }

    static func dismantleNSView(_ nsView: FocusTrackingTerminalView, coordinator: Coordinator) {
        coordinator.workspace?.unregisterLiveTerminal(for: coordinator.columnID)
    }

    /// Adds a ZDOTDIR override for zsh so it emits OSC 7 (current directory)
    /// on every prompt, without needing the user's own dotfiles changed. See
    /// ShellIntegration for what that synthetic rc file actually does.
    private func buildEnvironment(shell: String) -> [String]? {
        guard shell.hasSuffix("zsh"), let zdotdir = ShellIntegration.zdotdir() else { return nil }
        var env = ProcessInfo.processInfo.environment
        env["ZDOTDIR"] = zdotdir
        return env.map { "\($0.key)=\($0.value)" }
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        let columnID: UUID
        weak var workspace: WorkspaceModel?

        init(columnID: UUID, workspace: WorkspaceModel) {
            self.columnID = columnID
            self.workspace = workspace
        }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
            guard let directory, let path = ShellIntegration.parseDirectory(directory) else { return }
            Task { @MainActor [weak workspace, columnID] in
                workspace?.updateCurrentDirectory(for: columnID, path: path)
            }
        }

        func processTerminated(source: TerminalView, exitCode: Int32?) {}
    }
}
