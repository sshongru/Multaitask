import SwiftUI
import AppKit

// A plain SPM executable has no Info.plist declaring it as a UI app, so AppKit
// defaults its activation policy to `.prohibited` (no Dock icon, no window
// server connection, no visible windows). Force it into a normal foreground
// app so the SwiftUI window actually appears and can become key.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // A plain SPM executable also has no Info.plist CFBundleIconFile /
        // Assets.xcassets to source a Dock icon from, so without this the
        // Dock just shows a generic terminal-like placeholder icon. Setting
        // this at runtime works even without a packaged .app bundle.
        if let iconURL = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
    }
}

@main
struct MultaitaskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var workspace = WorkspaceModel()

    var body: some Scene {
        WindowGroup {
            ContentView(workspace: workspace)
        }
    }
}
