import SwiftUI

struct BrowserWindowPickerView: View {
    let columnID: UUID
    @ObservedObject var workspace: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedApp: BrowserApp = .chrome
    @State private var windows: [BrowserScripting.BrowserWindow] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Assign a Browser Window")
                .font(.headline)

            Picker("Browser", selection: $selectedApp) {
                ForEach(BrowserApp.allCases) { app in
                    Text(app.displayName).tag(app)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else if windows.isEmpty {
                    Text("No open \(selectedApp.displayName) windows found.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(windows, id: \.id) { window in
                        Button {
                            workspace.assignBrowserWindow(columnID: columnID, app: window.app, windowID: window.id, title: window.title)
                            dismiss()
                        } label: {
                            Text(window.title.isEmpty ? "Untitled Window" : window.title)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
            }
        }
        .padding()
        .frame(width: 420, height: 340)
        .task(id: selectedApp) { await loadWindows() }
    }

    private func loadWindows() async {
        isLoading = true
        errorMessage = nil
        let app = selectedApp
        do {
            windows = try await Task.detached(priority: .userInitiated) {
                try BrowserScripting.listWindows(app: app)
            }.value
        } catch {
            errorMessage = "Couldn't list \(app.displayName) windows. Make sure \(app.applicationName) is running, and that Automation access for this app is allowed in System Settings → Privacy & Security → Automation."
        }
        isLoading = false
    }
}
