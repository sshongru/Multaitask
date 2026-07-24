import Foundation

/// Chromium-based browsers we know how to dock, via their nearly-identical
/// AppleScript scripting dictionaries (id/bounds/index/activate on `window`).
enum BrowserApp: String, CaseIterable, Identifiable, Codable {
    case chrome
    case edge

    var id: String { rawValue }

    /// The name AppleScript's `tell application "..."` needs.
    var applicationName: String {
        switch self {
        case .chrome: return "Google Chrome"
        case .edge: return "Microsoft Edge"
        }
    }

    var displayName: String {
        switch self {
        case .chrome: return "Chrome"
        case .edge: return "Edge"
        }
    }
}
