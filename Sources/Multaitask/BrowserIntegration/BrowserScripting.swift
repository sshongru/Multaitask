import Foundation
import AppKit

/// Thin wrapper around AppleScript control of a Chromium-based browser
/// (Chrome, Edge, ...). Each exposes a stable per-window `id`, a settable
/// `bounds`, and a settable `index` (1 = frontmost within that browser) —
/// enough to dock a real browser window into our UI without any
/// Accessibility permission or private window-reparenting API. The first
/// call to a given browser triggers macOS's standard one-time Automation
/// permission prompt ("... wants to control Google Chrome"/"Microsoft Edge").
enum BrowserScripting {
    struct BrowserWindow {
        let app: BrowserApp
        let id: Int
        let title: String
    }

    enum ScriptError: Error {
        case appleScriptFailed(String)
        case unexpectedResult
    }

    /// Runs on a background thread — AppleScript execution is synchronous and
    /// may block on the Automation permission dialog the first time it runs.
    static func listWindows(app: BrowserApp) throws -> [BrowserWindow] {
        let script = """
        tell application "\(app.applicationName)"
            set out to {}
            repeat with w in windows
                set end of out to ((id of w as text) & "|||" & (title of w))
            end repeat
            return out
        end tell
        """
        let descriptor = try run(script)
        var windows: [BrowserWindow] = []
        let count = descriptor.numberOfItems
        guard count > 0 else { return [] }
        for i in 1...count {
            guard let item = descriptor.atIndex(i)?.stringValue else { continue }
            let parts = item.components(separatedBy: "|||")
            guard parts.count == 2, let id = Int(parts[0]) else { continue }
            windows.append(BrowserWindow(app: app, id: id, title: parts[1]))
        }
        return windows
    }

    /// `rect` is in top-left-origin screen coordinates (the scripting
    /// convention shared by these browsers), i.e. already flipped from
    /// AppKit's bottom-left origin.
    static func setBounds(app: BrowserApp, windowID: Int, rect: CGRect) throws {
        let left = Int(rect.minX)
        let top = Int(rect.minY)
        let right = Int(rect.maxX)
        let bottom = Int(rect.maxY)
        let script = """
        tell application "\(app.applicationName)"
            set bounds of window id \(windowID) to {\(left), \(top), \(right), \(bottom)}
        end tell
        """
        _ = try run(script)
    }

    static func raiseAndActivate(app: BrowserApp, windowID: Int) throws {
        let script = """
        tell application "\(app.applicationName)"
            set index of window id \(windowID) to 1
            activate
        end tell
        """
        _ = try run(script)
    }

    @discardableResult
    private static func run(_ source: String) throws -> NSAppleEventDescriptor {
        guard let appleScript = NSAppleScript(source: source) else {
            throw ScriptError.unexpectedResult
        }
        var errorDict: NSDictionary?
        let result = appleScript.executeAndReturnError(&errorDict)
        if let errorDict {
            let message = (errorDict[NSAppleScript.errorMessage] as? String) ?? "Unknown AppleScript error"
            throw ScriptError.appleScriptFailed(message)
        }
        return result
    }
}
