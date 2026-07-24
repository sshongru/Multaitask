import Foundation

/// Best-effort OSC 7 ("report current directory") shell integration for zsh.
/// SwiftTerm already understands OSC 7 (see LocalProcessTerminalViewDelegate's
/// hostCurrentDirectoryUpdate), but nothing emits it unless the shell's
/// prompt hook is configured to — a plain `zsh -l` with no iTerm2-style
/// shell integration installed stays silent. Rather than require the user to
/// hand-edit their own dotfiles, we point ZDOTDIR at a synthetic rc file
/// that sources their real ~/.zshrc first (so nothing about their normal
/// setup changes) and then appends a precmd hook that emits the OSC 7
/// sequence on every new prompt.
enum ShellIntegration {
    /// nil if the shell isn't zsh, or if we couldn't prepare the rc file —
    /// callers should just skip the ZDOTDIR override in that case.
    static func zdotdir() -> String? {
        let fileManager = FileManager.default
        let dir = NSTemporaryDirectory() + "multaitask-zdotdir-\(NSUserName())"
        let envPath = dir + "/.zshenv"
        let rcPath = dir + "/.zshrc"

        // Read before /etc/zshrc, so it disables Apple Terminal's
        // Resume session-save/restore machinery (/etc/zshrc_Apple_Terminal)
        // before that even runs — it's meaningless here (we're not Terminal.app
        // and don't persist ZDOTDIR across launches) and otherwise sometimes
        // prints "Saving session..."/"command not found" cruft at shell start.
        let envScript = "export SHELL_SESSIONS_DISABLE=1\n"

        let script = """
        if [ -f "$HOME/.zshrc" ]; then
            source "$HOME/.zshrc"
        fi

        __multaitask_precmd() {
            printf '\\033]7;file://%s\\007' "$PWD"
        }
        if [[ -z "${precmd_functions[(r)__multaitask_precmd]}" ]]; then
            precmd_functions+=(__multaitask_precmd)
        fi
        # Report the starting directory immediately, rather than waiting for
        # the first command to run and a fresh prompt to trigger precmd.
        __multaitask_precmd
        """

        // Always rewrite (not just once) so changes to this script take
        // effect on the next launch instead of silently reusing a stale
        // cached copy from an earlier version of the app.
        do {
            try fileManager.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try envScript.write(toFile: envPath, atomically: true, encoding: .utf8)
            try script.write(toFile: rcPath, atomically: true, encoding: .utf8)
            return dir
        } catch {
            return nil
        }
    }

    /// Parses SwiftTerm's `hostCurrentDirectoryUpdate` payload, which per the
    /// OSC 7 spec is a "file://host/path" URL, into a plain filesystem path.
    static func parseDirectory(_ raw: String) -> String? {
        guard let url = URL(string: raw) else { return raw }
        if url.isFileURL {
            return url.path
        }
        // "file://hostname/path" with a non-"localhost" host component still
        // parses as a valid (non-file) URL; fall back to its path component.
        return url.path.isEmpty ? raw : url.path
    }
}
