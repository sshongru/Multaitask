import Foundation

/// Reads/writes the persisted terminal session to Application Support.
/// Load and save are both best-effort: any failure (missing file, corrupt
/// JSON, unwritable disk) is swallowed so a broken session file never
/// blocks the app from launching with its normal default columns.
enum SessionStore {
    private static let maxScrollbackLines = 500
    private static let maxScrollbackBytes = 200_000

    private static var fileURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Multaitask", isDirectory: true)
                    .appendingPathComponent("session.json")
    }

    static func load() -> PersistedSession? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PersistedSession.self, from: data)
    }

    static func save(_ session: PersistedSession) {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(session)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Best-effort only.
        }
    }

    static func truncate(scrollback: String) -> String {
        var lines = scrollback.components(separatedBy: "\n")
        if lines.count > maxScrollbackLines {
            lines = Array(lines.suffix(maxScrollbackLines))
        }
        var result = lines.joined(separator: "\n")
        if result.utf8.count > maxScrollbackBytes {
            result = String(decoding: Array(result.utf8.suffix(maxScrollbackBytes)), as: UTF8.self)
        }
        return result
    }
}
