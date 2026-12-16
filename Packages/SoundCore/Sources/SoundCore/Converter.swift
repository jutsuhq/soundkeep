import Accelerate
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Probes sources, converts them to any `AudioFormat`, and prepares waveform and frame previews.
public enum Converter {
    /// Duration and metadata title of the first audio track's asset.
    public static func probe(_ url: URL) async throws(ConversionError) -> SourceInfo {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw .unreadable
        }
        guard !tracks.isEmpty else { throw .noAudioTrack }

        let seconds: TimeInterval
        do {
            seconds = try await asset.load(.duration).seconds
        } catch {
            throw .unreadable
        }

        var title: String?
        if let metadata = try? await asset.load(.commonMetadata),
           let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierTitle).first,
           let value = try? await item.load(.stringValue),
           !value.isEmpty {
            title = value
        }
        return SourceInfo(duration: seconds.isFinite ? max(0, seconds) : 0, title: title)
    }

    /// Writes `job.destination` and returns the duration actually written. Throws `ConversionError` or `CancellationError`.
    public static func convert(_ job: ConversionJob, progress: @Sendable (Double) -> Void) async throws -> TimeInterval {
        var reader = try await PCMReader(url: job.source, range: effectiveRange(for: job))
        let temp = temporaryURL(for: job.destination, format: job.format)

        do {
            let sink = try makeSink(for: job, url: temp, sampleRate: reader.sampleRate, channels: reader.channels)
            let channels = reader.channels
            let estimatedFrames = max(1, reader.duration * reader.sampleRate)
            var fades = Fades(
                channels: channels,
                maxFrames: Int(1.5 * reader.sampleRate),
                fadeIn: job.fadeIn,
                fadeOut: job.fadeOut
            )
            var writtenFrames = 0
            var reported = 0.0

            func write(_ block: [Float]) async throws {
                guard !block.isEmpty else { return }
                // Float sources and mixed tracks can exceed full scale; AAC would keep the overs, 16-bit PCM would not.
                try await sink.write(vDSP.clip(block, to: -1...1))
                writtenFrames += block.count / channels
            }

            while true {
                try Task.checkCancellation()
                guard let block = try reader.next() else { break }
                try await write(fades.process(block))

                let fraction = min(1, Double(writtenFrames) / estimatedFrames)
                if fraction - reported >= 0.01 {
                    reported = fraction
                    progress(fraction)
                }
            }
            try await write(fades.finish())
            guard writtenFrames > 0 else { throw ConversionError.noAudioTrack }
            try await sink.finish()
            if job.format == .mp3 {
                try ID3.write(job.tags, artwork: job.artwork, to: temp)
            }

            if FileManager.default.fileExists(atPath: job.destination.path) {
                _ = try FileManager.default.replaceItemAt(job.destination, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: job.destination)
            }
            progress(1)
            return Double(writtenFrames) / reader.sampleRate
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw map(error)
        }
    }

    /// Bytes a file of `duration` seconds is expected to occupy, including container overhead.
    public static func estimatedBytes(_ format: AudioFormat, bitrate: Bitrate, duration: TimeInterval) -> Int64 {
        let payload: Double
        switch format {
        case .mp3, .m4a, .m4r:
            payload = Double(bitrate.rawValue) * 1000 / 8 * duration
        case .wav, .aiff:
            payload = 44_100 * 2 * 2 * duration
        }
        return Int64(max(0, payload)) + 65_536
    }

    /// `count` loudness peaks (0...1, max abs per bucket) over the whole file, read mono at 8 kHz.
    public static func peaks(_ url: URL, count: Int) async throws(ConversionError) -> [Float] {
        guard count > 0 else { return [] }
        var reader = try await PCMReader(url: url, range: nil, sampleRate: 8_000, channels: 1)
        let estimatedFrames = max(1, Int((reader.duration * reader.sampleRate).rounded()))
        var peaks = [Float](repeating: 0, count: count)
        var frame = 0
        while let block = try reader.next() {
            for sample in block {
                let index = min(count - 1, frame * count / estimatedFrames)
                peaks[index] = max(peaks[index], abs(sample))
                frame += 1
            }
        }
        return peaks
    }

    /// JPEG (quality 0.8) of the video frame at `seconds`; nil for audio-only files or on failure.
    public static func frame(_ url: URL, at seconds: TimeInterval, maxPixels: Int = 600) async -> Data? {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else {
            return nil
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        guard let image = try? await generator.image(at: time).image else { return nil }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func effectiveRange(for job: ConversionJob) -> Range<TimeInterval>? {
        guard let maxDuration = job.format.maxDuration else { return job.range }
        let start = max(0, job.range?.lowerBound ?? 0)
        let end = min(max(start, job.range?.upperBound ?? start + maxDuration), start + maxDuration)
        return start..<end
    }

    private static func temporaryURL(for destination: URL, format: AudioFormat) -> URL {
        let ext = switch format {
        case .mp3: "mp3"
        case .m4a, .m4r: "m4a"
        case .wav: "wav"
        case .aiff: "aiff"
        }
        return destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).\(ext)")
    }

    private static func makeSink(for job: ConversionJob, url: URL, sampleRate: Double, channels: Int) throws(ConversionError) -> AudioSink {
        switch job.format {
        case .mp3:
            try MP3Sink(url: url, bitrate: job.bitrate, sampleRate: sampleRate, channels: channels)
        case .m4a, .m4r:
            try AACSink(url: url, bitrate: job.bitrate, sampleRate: sampleRate, channels: channels,
                        tags: job.tags, artwork: job.artwork)
        case .wav, .aiff:
            try FileSink(url: url, format: job.format, sampleRate: sampleRate, channels: channels)
        }
    }

    private static func map(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let conversion = error as? ConversionError { return conversion }
        return ConversionError.encoderFailed
    }
}
