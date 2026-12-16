import Foundation

public enum AudioFormat: String, Codable, CaseIterable, Sendable {
    case mp3, m4a, wav, aiff, m4r

    public var fileExtension: String { rawValue }
    public var displayName: String { rawValue.uppercased() }
    /// WAV and AIFF are 16-bit PCM, so the bitrate picker does not apply.
    public var usesBitrate: Bool { self == .mp3 || self == .m4a || self == .m4r }
    /// iOS refuses ringtones longer than 30 seconds.
    public var maxDuration: TimeInterval? { self == .m4r ? 30 : nil }
}

public enum Bitrate: Int, Codable, CaseIterable, Sendable {
    case k128 = 128, k192 = 192, k256 = 256, k320 = 320
}

public struct Tags: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String

    public init(title: String, artist: String = "", album: String = "") {
        self.title = title
        self.artist = artist
        self.album = album
    }
}

public struct Track: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// File name inside the app's Documents folder, which the Files app shows.
    public var fileName: String
    public var tags: Tags
    public var format: AudioFormat
    public var bitrate: Bitrate?
    public var duration: TimeInterval
    public var size: Int64
    /// Name of the video or file the sound came from, e.g. "IMG_4120.MOV".
    public var sourceName: String?
    public var hasArtwork: Bool
    public let createdAt: Date

    public init(id: UUID = UUID(), fileName: String, tags: Tags, format: AudioFormat, bitrate: Bitrate?,
                duration: TimeInterval, size: Int64, sourceName: String?, hasArtwork: Bool, createdAt: Date = .now) {
        self.id = id
        self.fileName = fileName
        self.tags = tags
        self.format = format
        self.bitrate = bitrate
        self.duration = duration
        self.size = size
        self.sourceName = sourceName
        self.hasArtwork = hasArtwork
        self.createdAt = createdAt
    }
}

public struct Playlist: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var trackIDs: [UUID]

    public init(id: UUID = UUID(), name: String, trackIDs: [UUID] = []) {
        self.id = id
        self.name = name
        self.trackIDs = trackIDs
    }
}

/// Everything the library persists. `tracks` order is the manual sort order.
public struct LibraryIndex: Codable, Sendable, Equatable {
    public var tracks: [Track]
    public var playlists: [Playlist]

    public init(tracks: [Track] = [], playlists: [Playlist] = []) {
        self.tracks = tracks
        self.playlists = playlists
    }
}

public struct SourceInfo: Sendable, Equatable {
    public var duration: TimeInterval
    /// Title from the file's metadata, if it has one.
    public var title: String?

    public init(duration: TimeInterval, title: String?) {
        self.duration = duration
        self.title = title
    }
}

public struct ConversionJob: Sendable {
    public var source: URL
    /// Seconds within the source; nil converts all of it. Ringtones are clamped to `AudioFormat.maxDuration`.
    public var range: Range<TimeInterval>?
    public var format: AudioFormat
    public var bitrate: Bitrate
    public var tags: Tags
    /// JPEG written into the file's tags (MP3, M4A, M4R).
    public var artwork: Data?
    /// 1.5 s gain ramps at the start and end of the output.
    public var fadeIn: Bool
    public var fadeOut: Bool
    public var destination: URL

    public init(source: URL, range: Range<TimeInterval>? = nil, format: AudioFormat, bitrate: Bitrate, tags: Tags,
                artwork: Data? = nil, fadeIn: Bool = false, fadeOut: Bool = false, destination: URL) {
        self.source = source
        self.range = range
        self.format = format
        self.bitrate = bitrate
        self.tags = tags
        self.artwork = artwork
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.destination = destination
    }
}

public enum ConversionError: Error, Equatable, Sendable {
    case noAudioTrack
    case unreadable
    case encoderFailed
}
