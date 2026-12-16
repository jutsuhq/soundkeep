import Foundation
import Observation
import os
import SoundCore
import SwiftUI

@Observable
final class Library {
    enum ArtworkChange {
        case keep
        case set(Data)
        case remove
    }

    private(set) var index = LibraryIndex()
    /// Tracks removed by the last delete; their files are deleted 5 s later unless `undoDelete()` runs.
    private(set) var pendingDeletion: [Track] = []

    @ObservationIgnored private let store = LibraryStore()
    @ObservationIgnored private let log = Logger.soundkeep("Library")
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var reserved: Set<String> = []
    @ObservationIgnored private var deletionTask: Task<Void, Never>?
    @ObservationIgnored private var deletionSnapshot: LibraryIndex?
    @ObservationIgnored private var isLoaded = false


    func load() async {
        let stored = await store.load()
        let names = documentFileNames()
        var kept: [Track] = []
        var changed = false
        for track in stored.tracks {
            guard names.contains(track.fileName) else {
                changed = true
                continue
            }
            var current = track
            if let size = fileSize(fileURL(track)), size != track.size {
                current.size = size
                changed = true
            }
            kept.append(current)
        }
        index = LibraryIndex(tracks: kept, playlists: stored.playlists)
        if changed { await persist() }
        isLoaded = true
        importInbox()
    }

    /// Moves sounds made by the share extension into Documents and the index.
    func importInbox() {
        // Before load the index is about to be replaced, which would drop what is imported.
        guard isLoaded else { return }
        for (folder, track) in Inbox.pending() {
            let target = destination(title: track.tags.title, format: track.format)
            do {
                try FileManager.default.moveItem(at: folder.appending(path: track.fileName), to: target)
            } catch {
                log.error("Inbox import failed: \(error)")
                continue
            }
            var imported = track
            imported.fileName = target.lastPathComponent
            add(imported, artwork: try? Data(contentsOf: folder.appending(path: Inbox.coverFile)))
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func savePending() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        Task { await persist() }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            await self.persist()
        }
    }

    private func persist() async {
        saveTask = nil
        do {
            try await store.save(index)
        } catch {
            log.error("Save failed: \(error)")
        }
    }


    func fileURL(_ track: Track) -> URL {
        LibraryStore.documents.appending(path: track.fileName)
    }

    func artworkURL(_ id: UUID) -> URL {
        LibraryStore.artwork.appending(path: "\(id.uuidString).jpg")
    }

    func destination(title: String, format: AudioFormat) -> URL {
        let base = FileNaming.sanitized(title)
        let fileName = FileNaming.unique(base, ext: format.fileExtension, taken: takenNames())
        reserved.insert(fileName)
        return LibraryStore.documents.appending(path: fileName)
    }

    /// Frees a name from `destination(title:format:)` once its file is written or abandoned.
    func release(_ destination: URL) {
        reserved.remove(destination.lastPathComponent)
    }


    func add(_ track: Track, artwork: Data?) {
        var track = track
        if let artwork, writeArtwork(artwork, id: track.id) {
            track.hasArtwork = true
        }
        index.tracks.insert(track, at: 0)
        scheduleSave()
    }

    func update(_ id: UUID, tags: Tags, artwork change: ArtworkChange) async throws {
        guard let old = index.track(id) else { return }
        let artworkData: Data?
        switch change {
        case .keep: artworkData = try? Data(contentsOf: artworkURL(id))
        case .set(let data): artworkData = data
        case .remove: artworkData = nil
        }

        let source = fileURL(old)
        var target = source
        if tags.title != old.tags.title {
            let base = FileNaming.sanitized(tags.title)
            let fileName = FileNaming.unique(base, ext: old.format.fileExtension, taken: takenNames(excluding: old.fileName))
            target = LibraryStore.documents.appending(path: fileName)
        }

        try await Tagging.write(tags, artwork: artworkData, to: source, format: old.format)
        if target != source {
            try FileManager.default.moveItem(at: source, to: target)
        }

        var track = old
        track.tags = tags
        track.fileName = target.lastPathComponent
        switch change {
        case .keep:
            break
        case .set(let data):
            if writeArtwork(data, id: id) { track.hasArtwork = true }
        case .remove:
            try? FileManager.default.removeItem(at: artworkURL(id))
            track.hasArtwork = false
        }
        if let size = fileSize(target) { track.size = size }
        replace(track)
        scheduleSave()
    }

    func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        commitPendingDeletion()
        let snapshot = index
        let removed = index.remove(ids)
        guard !removed.isEmpty else { return }
        deletionSnapshot = snapshot
        pendingDeletion = removed
        deletionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.commitPendingDeletion()
        }
        scheduleSave()
    }

    func undoDelete() {
        guard let snapshot = deletionSnapshot else { return }
        deletionTask?.cancel()
        deletionTask = nil
        deletionSnapshot = nil
        pendingDeletion = []
        index = snapshot
        scheduleSave()
    }

    func moveTracks(fromOffsets source: IndexSet, toOffset destination: Int) {
        index.tracks.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }


    @discardableResult
    func createPlaylist(_ name: String, trackIDs: [UUID] = []) -> Playlist {
        let playlist = Playlist(name: name, trackIDs: trackIDs)
        index.playlists.append(playlist)
        scheduleSave()
        return playlist
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        guard let position = playlistPosition(id) else { return }
        index.playlists[position].name = name
        scheduleSave()
    }

    func deletePlaylist(_ id: UUID) {
        guard let position = playlistPosition(id) else { return }
        index.playlists.remove(at: position)
        scheduleSave()
    }

    func add(_ trackIDs: [UUID], toPlaylist id: UUID) {
        guard let position = playlistPosition(id) else { return }
        var existing = Set(index.playlists[position].trackIDs)
        let added = trackIDs.filter { existing.insert($0).inserted }
        guard !added.isEmpty else { return }
        index.playlists[position].trackIDs.append(contentsOf: added)
        scheduleSave()
    }

    func removeFromPlaylist(_ id: UUID, at offsets: IndexSet) {
        guard let position = playlistPosition(id) else { return }
        index.playlists[position].trackIDs.remove(atOffsets: offsets)
        scheduleSave()
    }

    func movePlaylistTracks(_ id: UUID, fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let position = playlistPosition(id) else { return }
        index.playlists[position].trackIDs.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    func tracks(in playlist: Playlist) -> [Track] {
        playlist.trackIDs.compactMap { index.track($0) }
    }


    private func playlistPosition(_ id: UUID) -> Int? {
        index.playlists.firstIndex { $0.id == id }
    }

    private func replace(_ track: Track) {
        guard let position = index.tracks.firstIndex(where: { $0.id == track.id }) else { return }
        index.tracks[position] = track
    }

    /// Names in the index and in Documents; a track's own file can be excluded before renaming it.
    private func takenNames(excluding excluded: String? = nil) -> Set<String> {
        var names = Set(index.tracks.map(\.fileName)).union(documentFileNames()).union(reserved)
        if let excluded { names.remove(excluded) }
        return names
    }

    private func documentFileNames() -> Set<String> {
        let contents = try? FileManager.default.contentsOfDirectory(atPath: LibraryStore.documents.path)
        return Set(contents ?? [])
    }

    private func fileSize(_ url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    @discardableResult
    private func writeArtwork(_ data: Data, id: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at: LibraryStore.artwork, withIntermediateDirectories: true)
            try data.write(to: artworkURL(id), options: .atomic)
            return true
        } catch {
            log.error("Artwork write failed: \(error)")
            return false
        }
    }

    /// Deletes the files of the last delete for good; a newer delete or the undo timer calls this.
    private func commitPendingDeletion() {
        deletionTask?.cancel()
        deletionTask = nil
        let tracks = pendingDeletion
        pendingDeletion = []
        deletionSnapshot = nil
        for track in tracks {
            try? FileManager.default.removeItem(at: fileURL(track))
            try? FileManager.default.removeItem(at: artworkURL(track.id))
        }
    }
}
