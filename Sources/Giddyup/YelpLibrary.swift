import Foundation
import GiddyupKit

/// Keeps the user's own yelp sounds. A chosen file is copied into the app's folder in
/// Application Support, so it keeps working if the original is moved or deleted.
@MainActor
struct YelpLibrary {
    let folder: URL

    /// The library in `~/Library/Application Support/Giddyup/Yelps`.
    static func standard() throws -> YelpLibrary {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return YelpLibrary(folder: support.appendingPathComponent("Giddyup/Yelps", isDirectory: true))
    }

    /// The sound stored for an agent, if there is one.
    func url(for kind: AgentKind) -> URL? {
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return contents.first { $0.deletingPathExtension().lastPathComponent == kind.rawValue }
    }

    /// Copies `source` in as the agent's yelp, replacing any earlier one, and returns
    /// where the copy lives.
    @discardableResult
    func install(_ source: URL, for kind: AgentKind) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Copy to a temporary name first, so a failed copy never costs the old sound.
        let staged = folder.appendingPathComponent("incoming-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: source, to: staged)
        remove(for: kind)
        let destination = folder
            .appendingPathComponent(kind.rawValue)
            .appendingPathExtension(source.pathExtension)
        try FileManager.default.moveItem(at: staged, to: destination)
        return destination
    }

    func remove(for kind: AgentKind) {
        while let existing = url(for: kind) {
            do {
                try FileManager.default.removeItem(at: existing)
            } catch {
                return
            }
        }
    }
}
