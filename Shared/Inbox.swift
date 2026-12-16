import Foundation
import SoundCore

/// Sounds the share extension made, waiting in the app group until the app moves them into its library.
/// Each sound has its own folder: the audio file, `cover.jpg` if any, and `track.json`, written last to mark the folder complete.
nonisolated enum Inbox {
    static let folder = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: AppSettings.group)!
        .appending(path: "Inbox", directoryHint: .isDirectory)
    static let trackFile = "track.json"
    static let coverFile = "cover.jpg"

    static func makeFolder() throws -> URL {
        let url = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func complete(_ folder: URL, track: Track, cover: Data?) throws {
        if let cover { try cover.write(to: folder.appending(path: coverFile)) }
        try JSONEncoder().encode(track).write(to: folder.appending(path: trackFile), options: .atomic)
    }

    /// Complete folders, oldest first.
    static func pending() -> [(folder: URL, track: Track)] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: trackFile)),
                  let track = try? JSONDecoder().decode(Track.self, from: data) else { return nil }
            return (folder, track)
        }
        .sorted { $0.track.createdAt < $1.track.createdAt }
    }
}
