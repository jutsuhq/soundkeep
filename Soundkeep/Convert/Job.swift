import Foundation
import Observation
import SoundCore

@Observable final class Job: Identifiable {
    enum Failure: Equatable {
        case noSpace(needed: Int64, free: Int64)
        case interrupted
        case unreadable
        case encoderFailed
        case loadFailed
    }

    enum Phase: Equatable {
        case loading(Double)        // transfer from Photos/iCloud, 0...1
        case ready                  // probed, has audio
        case waiting                // queued for conversion
        case converting(Double)
        case done(UUID)             // track id in the library
        case skipped                // no audio track
        case failed(Failure)
        case cancelled
    }

    let id = UUID()
    /// The file name is only known once a Photos item finishes downloading, so the queue updates it then.
    var sourceName: String
    var source: URL?                // local file once loaded
    /// Set when re-converting a library track: its cover is reused instead of a video frame.
    var sourceTrack: UUID?
    var info: SourceInfo?
    var title: String
    var artist = ""
    var album = ""
    var range: Range<TimeInterval>?
    var fadeIn = false
    var fadeOut = false
    var phase: Phase
    /// A frame of the video, or the re-converted track's own cover, ready before converting starts.
    var autoCover: Data?
    var coverChoice: CoverChoice = .auto

    enum CoverChoice: Equatable {
        case auto
        case custom(Data)
        case none
    }

    var cover: Data? {
        switch coverChoice {
        case .auto: autoCover
        case .custom(let data): data
        case .none: nil
        }
    }

    var length: TimeInterval? {
        if let range { return range.upperBound - range.lowerBound }
        return info?.duration
    }

    var isFinished: Bool {
        switch phase {
        case .done, .skipped, .failed, .cancelled: true
        case .loading, .ready, .waiting, .converting: false
        }
    }

    init(sourceName: String, title: String, phase: Phase) {
        self.sourceName = sourceName
        self.title = title
        self.phase = phase
    }
}
