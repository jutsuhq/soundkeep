# Soundkeep architecture

## Layout

```
Packages/SoundCore            Swift package, no UI, tested with `swift test` on the Mac
  Sources/CLAME               LAME 3.100 encoder sources (LGPL, see COPYING)
  Sources/SoundCore
    Models.swift              AudioFormat, Bitrate, Tags, Track, Playlist, LibraryIndex, SourceInfo, ConversionJob, ConversionError
    PCMReader.swift           AVAssetReader → interleaved Float32 blocks
    AudioSink.swift           AudioSink protocol + FileSink (AVAudioFile: WAV, AIFF, AAC)
    MP3Sink.swift             LAME wrapper
    ID3.swift                 ID3v2.3 tag builder and in-place rewrite
    Tagging.swift             Writes tags into MP3 (ID3) and M4A/M4R (passthrough export)
    Converter.swift           probe, convert, estimatedBytes, peaks, frame
    LibraryQuery.swift        search, sort, filter, delete, file naming
    PlayQueue.swift           play order, repeat, shuffle
Soundkeep                     the app (default actor isolation: MainActor)
  App/                        SoundkeepApp, RootView
  DesignSystem/               Glow, glass helpers
  Library/                    LibraryStore (disk), Library (@Observable model)
  Convert/                    Job, ConversionQueue, imports
  Player/                     Player (AVPlayer, Now Playing, remote commands, sleep timer)
  Features/<Screen>/          SwiftUI views, one folder per screen area
Shared/                       compiled into the app and the share extension: AppSettings, Log, Theme
                              (FormatBadge, button styles), Inbox, Localizable.xcstrings
SoundkeepShare/               share extension: ShareViewController, ShareModel, ShareView
```

Rules:
- No external packages. No duplicate helpers: before adding one, grep the tree.
- SoundCore is `nonisolated` by default and has no UIKit/SwiftUI. Everything that can be tested without UI lives there.
- Errors the user sees are `ConversionError` cases mapped to text in the app.
- Strings in views are `LocalizedStringKey` literals in `Shared/Localizable.xcstrings`: English source, translated into 14 languages. Russian and Ukrainian counts use explicit plural forms, because automatic grammar agreement does not cover Russian.

## Storage

| What | Where |
|---|---|
| Audio files | `Documents/<Title>.<ext>` — the Files app shows them under "On My iPhone › Soundkeep" |
| Library index | `Application Support/Library.json` (`LibraryIndex`, ISO-8601 dates) |
| Artwork | `Application Support/Artwork/<track-id>.jpg` |
| Imported sources | `tmp/Import/<uuid>/<original name>`; deleted after the job ends |

`Track.fileName` is the only link between the index and Documents. A file renamed or deleted in the Files app is reconciled on launch: tracks whose file is gone are dropped.

## SoundCore API

Models are in `Models.swift` (read it; it is short). The rest:

```swift
// PCMReader.swift (internal)
struct PCMReader: ~Copyable {
    let sampleRate: Double          // 32 000, 44 100 or 48 000 (LAME rates); source rate when it is one, else 44 100
    let channels: Int               // 1 or 2
    let duration: TimeInterval      // of the range being read
    init(url: URL, range: Range<TimeInterval>?, sampleRate: Double? = nil, channels: Int = 2) async throws(ConversionError)
    mutating func next() throws(ConversionError) -> [Float]?   // interleaved block, nil at the end
}

// AudioSink.swift (internal)
protocol AudioSink: AnyObject {
    func write(_ interleaved: [Float]) throws(ConversionError)
    func finish() throws(ConversionError)
}
final class FileSink: AudioSink {   // .wav/.aiff 16-bit PCM, .m4a/.m4r AAC at the bitrate
    init(url: URL, format: AudioFormat, bitrate: Bitrate, sampleRate: Double, channels: Int) throws(ConversionError)
}

// MP3Sink.swift (internal)
final class MP3Sink: AudioSink {    // CBR, quality 2, Xing/LAME info frame written over the first frame on finish
    init(url: URL, bitrate: Bitrate, sampleRate: Double, channels: Int) throws(ConversionError)
}

// ID3.swift (internal)
enum ID3 {
    static func tag(_ tags: Tags, artwork: Data?) -> Data        // ID3v2.3, UTF-16 text, APIC front cover
    static func write(_ tags: Tags, artwork: Data?, to url: URL) throws   // replaces an existing ID3v2 tag
}

// Tagging.swift
public enum Tagging {
    public static func write(_ tags: Tags, artwork: Data?, to url: URL, format: AudioFormat) async throws
}

// Converter.swift
public enum Converter {
    public static func probe(_ url: URL) async throws(ConversionError) -> SourceInfo
    /// Writes `job.destination`; returns the output duration. Throws ConversionError or CancellationError.
    public static func convert(_ job: ConversionJob, progress: @Sendable (Double) -> Void) async throws -> TimeInterval
    public static func estimatedBytes(_ format: AudioFormat, bitrate: Bitrate, duration: TimeInterval) -> Int64
    public static func peaks(_ url: URL, count: Int) async throws(ConversionError) -> [Float]   // 0...1
    public static func frame(_ url: URL, at seconds: TimeInterval, maxPixels: Int = 600) async -> Data?   // JPEG
}

// LibraryQuery.swift
public enum TrackSort: String, Codable, CaseIterable, Sendable { case newest, oldest, name, length, size, manual }
public enum TrackFilter: Hashable, Sendable { case all, format(AudioFormat) }
extension LibraryIndex {
    public func tracks(_ filter: TrackFilter, sort: TrackSort, query: String) -> [Track]
    public func playlists(matching query: String) -> [Playlist]
    public func track(_ id: UUID) -> Track?
    public var totalSize: Int64 { get }
    @discardableResult public mutating func remove(_ ids: Set<UUID>) -> [Track]
}
public enum FileNaming {
    public static func sanitized(_ name: String) -> String
    public static func unique(_ base: String, ext: String, taken: Set<String>) -> String
    public static func title(fromSourceName name: String) -> String
}

// PlayQueue.swift
public enum RepeatMode: String, Codable, CaseIterable, Sendable { case off, all, one }
public struct PlayQueue: Equatable, Sendable { ... }   // see the task brief
```

Conversion pipeline: `PCMReader` → optional fades → `MP3Sink` or `FileSink` writing `<destination>.part` → `Tagging.write` → move to `destination`. Progress is frames read / total frames. `Task.checkCancellation()` runs between blocks; on any error the `.part` file is removed.

## App

Environment objects, created once in `SoundkeepApp`:

```swift
@Observable final class Library          // Library/Library.swift — index + file operations, debounced save
@Observable final class ConversionQueue  // Convert/ConversionQueue.swift — jobs, sequential conversion
@Observable final class Player           // Player/Player.swift — playback of library tracks
```

Screen map (mockup id → view):

| Mockup | View |
|---|---|
| O1–O6 | `Features/Onboarding/OnboardingView` |
| 03, 08, 08a, 08b, 09, 09a, 19 | `Features/Library/LibraryView`, `TrackRow` |
| 04 | system `PhotosPicker` / `fileImporter` |
| 05, 05a | `Features/Convert/ConvertSheet` |
| 10 | `Features/Trim/TrimView` |
| 06, 06a, 07 | `Features/Convert/QueueView` |
| 11, 16 | `Features/Track/TrackView`, `TagEditor` |
| 12, 13 | `Features/Player/PlayerView`, `UpNextView` |
| bottom bar | `Features/Player/MiniPlayer` |
| 14 | `Features/Playlists/PlaylistsView`, `PlaylistView` |
| 18 | `Features/Settings/SettingsView` |
| 17 | `SoundkeepShare/ShareView` |

Settings are `@AppStorage` keys in `Shared/AppSettings.swift`, stored in the `group.app.soundkeep` app group so the share extension converts with the same defaults. Appearance defaults to dark.

## Share extension handoff

The extension cannot write to the app's Documents. It converts into `Inbox/<UUID>/` in the app group container and writes `track.json` last; a folder without it is incomplete and ignored. The app moves complete folders into Documents and the library on launch and on every return to the foreground (`Library.importInbox`).
