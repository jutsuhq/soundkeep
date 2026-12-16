import Foundation
import SoundCore

/// The JSON index on disk. Audio lives in Documents so the Files app shows it.
actor LibraryStore {
    nonisolated static let documents = URL.documentsDirectory
    nonisolated static let support = URL.applicationSupportDirectory
    nonisolated static let artwork = support.appending(path: "Artwork", directoryHint: .isDirectory)
    private let file = LibraryStore.support.appending(path: "Library.json")

    func load() -> LibraryIndex {
        guard let data = try? Data(contentsOf: file) else { return LibraryIndex() }
        return (try? Self.decoder.decode(LibraryIndex.self, from: data)) ?? LibraryIndex()
    }

    func save(_ index: LibraryIndex) throws {
        try FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: Self.artwork, withIntermediateDirectories: true)
        try Self.encoder.encode(index).write(to: file, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
