import Foundation

struct PersistedTerminal: Codable {
    var id: UUID
    var currentDirectory: String?
    var scrollback: String?
}

struct PersistedSession: Codable {
    var version: Int = 1
    var terminals: [PersistedTerminal]
}
