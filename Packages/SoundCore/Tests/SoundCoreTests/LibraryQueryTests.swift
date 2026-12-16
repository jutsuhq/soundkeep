import Foundation
import Testing
@testable import SoundCore

private func makeTrack(
    title: String,
    artist: String = "",
    album: String = "",
    format: AudioFormat = .mp3,
    duration: TimeInterval = 60,
    size: Int64 = 1_000,
    createdAt: Date = Date(timeIntervalSince1970: 0)
) -> Track {
    Track(
        fileName: "\(title).mp3",
        tags: Tags(title: title, artist: artist, album: album),
        format: format,
        bitrate: format.usesBitrate ? .k256 : nil,
        duration: duration,
        size: size,
        sourceName: nil,
        hasArtwork: false,
        createdAt: createdAt
    )
}

private func makeIndex() -> LibraryIndex {
    let early = makeTrack(title: "Alpha", artist: "Zed", album: "First", format: .mp3, duration: 30, size: 300,
                          createdAt: Date(timeIntervalSince1970: 100))
    let middle = makeTrack(title: "Café", artist: "Beta", album: "Second", format: .m4a, duration: 120, size: 900,
                           createdAt: Date(timeIntervalSince1970: 200))
    let late = makeTrack(title: "beta Two", artist: "Café Band", album: "Third", format: .wav, duration: 60, size: 600,
                         createdAt: Date(timeIntervalSince1970: 300))
    return LibraryIndex(tracks: [middle, late, early])
}

@Suite("LibraryQuery")
struct LibraryQueryTests {
    @Test("Search matches title, artist and album")
    func searchMatchesAllFields() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .manual, query: "Alpha").map(\.tags.title) == ["Alpha"])
        #expect(index.tracks(.all, sort: .manual, query: "Zed").map(\.tags.title) == ["Alpha"])
        #expect(index.tracks(.all, sort: .manual, query: "Second").map(\.tags.title) == ["Café"])
        #expect(index.tracks(.all, sort: .manual, query: "Beta").count == 2)
        #expect(index.tracks(.all, sort: .manual, query: "  ").count == 3)
    }

    @Test("Search ignores case and diacritics")
    func searchIsCaseAndDiacriticInsensitive() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .manual, query: "cafe").map(\.tags.title) == ["Café", "beta Two"])
        #expect(index.tracks(.all, sort: .manual, query: "CAFÉ").count == 2)
    }

    @Test("Sort newest and oldest")
    func sortByDate() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .newest, query: "").map(\.tags.title) == ["beta Two", "Café", "Alpha"])
        #expect(index.tracks(.all, sort: .oldest, query: "").map(\.tags.title) == ["Alpha", "Café", "beta Two"])
    }

    @Test("Sort by name")
    func sortByName() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .name, query: "").map(\.tags.title) == ["Alpha", "beta Two", "Café"])
    }

    @Test("Sort by length keeps longest first")
    func sortByLength() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .length, query: "").map(\.tags.title) == ["Café", "beta Two", "Alpha"])
    }

    @Test("Sort by size keeps largest first")
    func sortBySize() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .size, query: "").map(\.tags.title) == ["Café", "beta Two", "Alpha"])
    }

    @Test("Manual keeps stored order")
    func sortManual() {
        let index = makeIndex()
        #expect(index.tracks(.all, sort: .manual, query: "").map(\.tags.title) == ["Café", "beta Two", "Alpha"])
    }

    @Test("Format filter keeps only that format")
    func filterByFormat() {
        let index = makeIndex()
        #expect(index.tracks(.format(.m4a), sort: .manual, query: "").map(\.tags.title) == ["Café"])
        #expect(index.tracks(.format(.aiff), sort: .manual, query: "").isEmpty)
    }

    @Test("Playlist search uses name or track title")
    func playlistSearch() {
        let index = makeIndex()
        let alphaID = index.tracks[2].id
        let caféID = index.tracks[0].id
        var withPlaylists = index
        withPlaylists.playlists = [
            Playlist(name: "Drive", trackIDs: [alphaID]),
            Playlist(name: "Chill", trackIDs: [caféID]),
            Playlist(name: "Empty"),
        ]
        #expect(withPlaylists.playlists(matching: "").count == 3)
        #expect(withPlaylists.playlists(matching: "driv").map(\.name) == ["Drive"])
        #expect(withPlaylists.playlists(matching: "cafe").map(\.name) == ["Chill"])
        #expect(withPlaylists.playlists(matching: "nothing").isEmpty)
    }

    @Test("Lookup and total size")
    func lookupAndTotalSize() {
        let index = makeIndex()
        let wanted = index.tracks[1]
        #expect(index.track(wanted.id) == wanted)
        #expect(index.track(UUID()) == nil)
        #expect(index.totalSize == 1_800)
    }

    @Test("Remove drops tracks and cleans playlists")
    func removeCleansPlaylists() {
        var index = makeIndex()
        let removedID = index.tracks[0].id
        let secondID = index.tracks[1].id
        let thirdID = index.tracks[2].id
        index.playlists = [Playlist(name: "Mix", trackIDs: [removedID, secondID, removedID])]

        let removed = index.remove([removedID])

        #expect(removed.map(\.id) == [removedID])
        #expect(index.tracks.map(\.id) == [secondID, thirdID])
        #expect(index.playlists[0].trackIDs == [secondID])
    }
}

@Suite("FileNaming")
struct FileNamingTests {
    @Test("Sanitized replaces separators and collapses whitespace")
    func sanitizedSeparators() {
        #expect(FileNaming.sanitized("a/b:c") == "a b c")
        #expect(FileNaming.sanitized("a\\\\b") == "a b")
        #expect(FileNaming.sanitized("  my   clip  ") == "my clip")
        #expect(FileNaming.sanitized("tab\there\nline") == "tab here line")
    }

    @Test("Sanitized handles empty and hidden names")
    func sanitizedEdgeCases() {
        #expect(FileNaming.sanitized("   ") == "Sound")
        #expect(FileNaming.sanitized("") == "Sound")
        #expect(FileNaming.sanitized(".hidden") == "hidden")
        #expect(FileNaming.sanitized("...") == "Sound")
    }

    @Test("Sanitized caps the name at 120 characters")
    func sanitizedCap() {
        let name = FileNaming.sanitized(String(repeating: "a", count: 200))
        #expect(name.count == 120)
    }

    @Test("Unique picks the first free name ignoring case")
    func uniqueNames() {
        #expect(FileNaming.unique("Song", ext: "mp3", taken: []) == "Song.mp3")
        #expect(FileNaming.unique("Song", ext: "mp3", taken: ["song.MP3"]) == "Song 2.mp3")
        #expect(FileNaming.unique("Song", ext: "mp3", taken: ["Song.mp3", "song 2.MP3"]) == "Song 3.mp3")
    }

    @Test("Title drops the source extension")
    func titleFromSourceName() {
        #expect(FileNaming.title(fromSourceName: "IMG_4120.MOV") == "IMG_4120")
        #expect(FileNaming.title(fromSourceName: "My clip.mp4") == "My clip")
        #expect(FileNaming.title(fromSourceName: "noextension") == "noextension")
        #expect(FileNaming.title(fromSourceName: ".hidden") == ".hidden")
    }
}
