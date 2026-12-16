import Foundation
import Observation
import os
import SoundCore
import UniformTypeIdentifiers

/// One shared video or audio file converted inside the extension; the result goes to the `Inbox` for the app to pick up.
@Observable
final class ShareModel {
    enum Phase: Equatable {
        case loading, ready, noAudio, failed, converting(Double), done
    }

    private(set) var phase = Phase.loading
    var format = AppSettings.format
    let bitrate = AppSettings.bitrate
    private(set) var title = ""
    private(set) var duration: TimeInterval = 0
    private(set) var thumbnail: Data?
    private(set) var isVideo = true

    @ObservationIgnored private var source: URL?
    @ObservationIgnored private var sourceName = ""
    @ObservationIgnored private var conversion: Task<Void, Never>?
    @ObservationIgnored private let log = Logger.soundkeep("Share")

    func load(_ provider: NSItemProvider?) async {
        guard let provider, let source = try? await copy(provider) else {
            phase = .failed
            return
        }
        self.source = source
        isVideo = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
        sourceName = source.lastPathComponent
        do {
            let info = try await Converter.probe(source)
            title = AppSettings.title(info, sourceName: sourceName)
            duration = info.duration
            thumbnail = await Converter.frame(source, at: min(1, info.duration / 2))
            phase = .ready
        } catch {
            phase = error == .noAudioTrack ? .noAudio : .failed
        }
    }

    func extract() {
        guard let source, phase == .ready else { return }
        phase = .converting(0)
        let format = format
        let tags = Tags(title: title)
        let artwork = thumbnail
        conversion = Task {
            var folder: URL?
            do {
                let inbox = try Inbox.makeFolder()
                folder = inbox
                let destination = inbox.appending(path: FileNaming.sanitized(title) + "." + format.fileExtension)
                let job = ConversionJob(source: source, format: format, bitrate: bitrate, tags: tags,
                                        artwork: artwork, destination: destination)
                let length = try await Converter.convert(job) { value in
                    Task { @MainActor in
                        if case .converting = self.phase { self.phase = .converting(value) }
                    }
                }
                let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                let track = Track(fileName: destination.lastPathComponent, tags: tags, format: format,
                                  bitrate: format.usesBitrate ? bitrate : nil, duration: length, size: size,
                                  sourceName: sourceName, hasArtwork: artwork != nil)
                try Inbox.complete(inbox, track: track, cover: artwork)
                phase = .done
            } catch {
                if let folder { try? FileManager.default.removeItem(at: folder) }
                if !(error is CancellationError) {
                    log.error("Share conversion failed: \(error)")
                    phase = .failed
                }
            }
            try? FileManager.default.removeItem(at: source.deletingLastPathComponent())
        }
    }

    func cancel() {
        if let conversion {
            conversion.cancel()
        } else if let source {
            try? FileManager.default.removeItem(at: source.deletingLastPathComponent())
        }
    }

    /// The provider's file is deleted when its handler returns, so it is copied inside the handler.
    /// That file is named after its type ("QuickTime movie"), so the copy takes the provider's suggested name.
    private func copy(_ provider: NSItemProvider) async throws -> URL {
        let name = provider.suggestedName
        let type: UTType = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) ? .movie : .audio
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type) { url, _, error in
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    return
                }
                do {
                    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let base = name ?? url.deletingPathExtension().lastPathComponent
                    let copy = folder.appending(path: base).appendingPathExtension(url.pathExtension)
                    try FileManager.default.copyItem(at: url, to: copy)
                    continuation.resume(returning: copy)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
