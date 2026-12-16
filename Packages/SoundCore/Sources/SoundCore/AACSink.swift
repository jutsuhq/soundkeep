import AVFoundation

/// M4A and M4R as AAC through AVAssetWriter, with the tags and artwork written in the same pass.
final class AACSink: AudioSink {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let pcm: CMAudioFormatDescription
    private let channels: Int
    private let sampleRate: CMTimeScale
    private var writtenFrames: Int64 = 0

    init(url: URL, bitrate: Bitrate, sampleRate: Double, channels: Int, tags: Tags, artwork: Data?) throws(ConversionError) {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(4 * channels),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(4 * channels),
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var pcm: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
                                             magicCookieSize: 0, magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &pcm) == noErr,
              let pcm, let pcmFormat = AVAudioFormat(streamDescription: &asbd) else {
            throw .encoderFailed
        }

        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        var settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVChannelLayoutKey: Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size),
        ]
        settings[AVEncoderBitRateKey] = Self.aacBitRate(bitrate.rawValue * 1000, from: pcmFormat, settings: settings)

        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        } catch {
            throw .encoderFailed
        }
        writer.metadata = Tagging.metadataItems(tags, artwork: artwork)
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else { throw .encoderFailed }
        writer.add(input)
        guard writer.startWriting() else { throw .encoderFailed }
        writer.startSession(atSourceTime: .zero)

        self.pcm = pcm
        self.channels = channels
        self.sampleRate = CMTimeScale(sampleRate)
    }

    deinit {
        if writer.status == .writing { writer.cancelWriting() }
    }

    func write(_ interleaved: [Float]) async throws {
        let frames = interleaved.count / channels
        guard frames > 0 else { return }
        let buffer = try sampleBuffer(interleaved, frames: frames)
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw ConversionError.encoderFailed }
            try await Task.sleep(for: .milliseconds(2))
        }
        guard input.append(buffer) else { throw ConversionError.encoderFailed }
        writtenFrames += Int64(frames)
    }

    func finish() async throws {
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw ConversionError.encoderFailed }
    }

    private func sampleBuffer(_ interleaved: [Float], frames: Int) throws(ConversionError) -> CMSampleBuffer {
        let length = frames * channels * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length,
                                                 blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == kCMBlockBufferNoErr,
              let block else {
            throw .encoderFailed
        }
        let copied = interleaved.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: length)
        }
        var buffer: CMSampleBuffer?
        guard copied == kCMBlockBufferNoErr,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                  allocator: nil, dataBuffer: block, formatDescription: pcm, sampleCount: frames,
                  presentationTimeStamp: CMTime(value: writtenFrames, timescale: sampleRate),
                  packetDescriptions: nil, sampleBufferOut: &buffer) == noErr,
              let buffer else {
            throw .encoderFailed
        }
        return buffer
    }

    /// The requested AAC bitrate, or the nearest one the encoder accepts at this rate and channel count
    /// (at 32 kHz, for example, it rejects 256 and 320 kbps).
    private static func aacBitRate(_ requested: Int, from pcm: AVAudioFormat, settings: [String: Any]) -> Int {
        guard let aac = AVAudioFormat(settings: settings),
              let converter = AVAudioConverter(from: pcm, to: aac),
              let rates = converter.applicableEncodeBitRates?.map(\.intValue), !rates.isEmpty else {
            return requested
        }
        return rates.filter { $0 <= requested }.max() ?? rates.min()!
    }
}
