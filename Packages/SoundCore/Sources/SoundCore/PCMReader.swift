import AVFoundation

/// Decodes the mix of an asset's enabled audio tracks to interleaved Float32 PCM.
struct PCMReader: ~Copyable {
    let sampleRate: Double
    let channels: Int
    let duration: TimeInterval

    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput

    init(url: URL, range: Range<TimeInterval>?, sampleRate: Double? = nil, channels: Int? = nil) async throws(ConversionError) {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw .unreadable
        }
        guard let first = tracks.first else { throw .noAudioTrack }
        // Alternate-language and commentary tracks are disabled; mixing them in would double the audio.
        var enabled: [AVAssetTrack] = []
        for track in tracks where (try? await track.load(.isEnabled)) ?? true {
            enabled.append(track)
        }
        let mixed = enabled.isEmpty ? [first] : enabled

        let assetDuration: CMTime
        do {
            assetDuration = try await asset.load(.duration)
        } catch {
            throw .unreadable
        }

        var formats: [AudioStreamBasicDescription] = []
        for track in mixed {
            for description in (try? await track.load(.formatDescriptions)) ?? [] {
                if let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                    formats.append(format)
                }
            }
        }
        let sourceRate = formats.first?.mSampleRate ?? 0
        let rate = sampleRate ?? ([32_000, 44_100, 48_000].contains(sourceRate) ? sourceRate : 44_100)
        // Mono sources stay mono: upmixing doubles the encoder's work and adds nothing.
        let sourceChannels = formats.map(\.mChannelsPerFrame).max() ?? 2
        let channelCount = (channels ?? Int(sourceChannels)) == 1 ? 1 : 2

        let assetSeconds = assetDuration.seconds
        let readRange: Range<TimeInterval>?
        if let range {
            let start = max(0, range.lowerBound)
            let end = max(start, range.upperBound)
            if assetSeconds.isFinite, assetSeconds > 0 {
                let clampedStart = min(start, assetSeconds)
                readRange = clampedStart..<min(end, assetSeconds)
            } else {
                readRange = start..<end
            }
        } else {
            readRange = nil
        }
        let readDuration = readRange.map { $0.upperBound - $0.lowerBound }
            ?? (assetSeconds.isFinite ? max(0, assetSeconds) : 0)

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channelCount,
        ]

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw .unreadable
        }
        let output = AVAssetReaderAudioMixOutput(audioTracks: mixed, audioSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw .unreadable }
        reader.add(output)
        if let readRange {
            reader.timeRange = CMTimeRange(
                start: CMTime(seconds: readRange.lowerBound, preferredTimescale: 600),
                duration: CMTime(seconds: readDuration, preferredTimescale: 600)
            )
        }
        guard reader.startReading() else { throw .unreadable }

        self.sampleRate = rate
        self.channels = channelCount
        self.duration = readDuration
        self.reader = reader
        self.output = output
    }

    /// Next interleaved block (whatever one CMSampleBuffer holds), nil at the end.
    mutating func next() throws(ConversionError) -> [Float]? {
        while true {
            guard let buffer = output.copyNextSampleBuffer() else {
                if reader.status == .failed { throw .unreadable }
                return nil
            }
            let samples = try Self.samples(from: buffer)
            if !samples.isEmpty { return samples }
        }
    }

    private static func samples(from buffer: CMSampleBuffer) throws(ConversionError) -> [Float] {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { throw .unreadable }
        let byteCount = CMBlockBufferGetDataLength(block)
        let capacity = byteCount / MemoryLayout<Float>.size
        guard capacity > 0 else { return [] }

        var status = kCMBlockBufferNoErr
        let samples = [Float](unsafeUninitializedCapacity: capacity) { destination, initializedCount in
            status = CMBlockBufferCopyDataBytes(
                block,
                atOffset: 0,
                dataLength: capacity * MemoryLayout<Float>.size,
                destination: destination.baseAddress!
            )
            if status == kCMBlockBufferNoErr { initializedCount = capacity }
        }
        guard status == kCMBlockBufferNoErr else { throw .unreadable }
        return samples
    }
}
