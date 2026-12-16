import AVFoundation
import CoreVideo
@testable import SoundCore

/// Sources the engine meets in the wild: odd rates, mono, hot levels, several audio tracks, video longer than its audio.
enum EdgeFixtures {
    /// Float32 WAV with a constant-amplitude 440 Hz sine on every channel.
    static func tone(seconds: Double, sampleRate: Double = 44_100, channels: Int = 2, amplitude: Float = 0.5) throws -> URL {
        let url = Fixtures.temp("wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = try pcm(seconds: seconds, sampleRate: sampleRate, channels: channels, amplitude: amplitude)
        try file.write(from: buffer)
        file.close()
        return url
    }

    /// A QuickTime movie with an H.264 video track of `videoSeconds` and AAC audio tracks of `audioSeconds`.
    /// `enabled` marks which audio tracks are enabled; each track has a different amplitude so tests can tell them apart.
    static func movie(videoSeconds: Double?, audioSeconds: Double, enabled: [Bool] = [true],
                      amplitudes: [Float]? = nil) async throws -> URL {
        let url = Fixtures.temp("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let sampleRate = 44_100.0

        var video: (AVAssetWriterInput, AVAssetWriterInputPixelBufferAdaptor)?
        if videoSeconds != nil {
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 64,
                AVVideoHeightKey: 64,
            ])
            input.expectsMediaDataInRealTime = false
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 64,
            ])
            writer.add(input)
            video = (input, adaptor)
        }

        let audioInputs = enabled.map { isEnabled in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000,
            ])
            input.expectsMediaDataInRealTime = false
            input.marksOutputTrackAsEnabled = isEnabled
            writer.add(input)
            return input
        }

        guard writer.startWriting() else { throw writer.error ?? Fixtures.FixtureError.badFormat }
        writer.startSession(atSourceTime: .zero)

        // AVAssetWriter interleaves tracks, so filling one input to the end before the next one stalls: feed them in turns.
        var feeds: [(input: AVAssetWriterInput, next: () throws -> Bool)] = []
        if let (input, adaptor) = video, let videoSeconds {
            let fps = 10
            let total = Int(videoSeconds * Double(fps))
            var index = 0
            feeds.append((input, {
                guard index < total else { return false }
                var pixels: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pixels)
                guard let pixels else { throw Fixtures.FixtureError.badFormat }
                CVPixelBufferLockBaseAddress(pixels, [])
                memset(CVPixelBufferGetBaseAddress(pixels), Int32(index * 20 % 255), CVPixelBufferGetDataSize(pixels))
                CVPixelBufferUnlockBaseAddress(pixels, [])
                adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
                index += 1
                return true
            }))
        }
        for (track, input) in audioInputs.enumerated() {
            let amplitude = amplitudes?[track] ?? 0.5
            let total = Int(audioSeconds * sampleRate)
            var start = 0
            feeds.append((input, {
                guard start < total else { return false }
                let count = min(4_096, total - start)
                input.append(try sampleBuffer(start: start, frames: count, sampleRate: sampleRate, amplitude: amplitude))
                start += count
                return true
            }))
        }
        var open = Array(feeds.indices)
        while !open.isEmpty {
            var progressed = false
            for index in open where feeds[index].input.isReadyForMoreMediaData {
                progressed = true
                if try !feeds[index].next() {
                    feeds[index].input.markAsFinished()
                    open.removeAll { $0 == index }
                }
            }
            if !progressed { try await Task.sleep(for: .milliseconds(2)) }
            if writer.status == .failed { throw writer.error ?? Fixtures.FixtureError.badFormat }
        }

        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Fixtures.FixtureError.badFormat }
        return url
    }

    static func pcm(seconds: Double, sampleRate: Double, channels: Int, amplitude: Float) throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * sampleRate)),
              let data = buffer.floatChannelData
        else { throw Fixtures.FixtureError.badFormat }
        buffer.frameLength = buffer.frameCapacity
        let step = 2 * Double.pi * 440 / sampleRate
        for frame in 0..<Int(buffer.frameLength) {
            let value = amplitude * Float(sin(step * Double(frame)))
            for channel in 0..<channels { data[channel][frame] = value }
        }
        return buffer
    }

    private static func sampleBuffer(start: Int, frames: Int, sampleRate: Double, amplitude: Float) throws -> CMSampleBuffer {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2,
            mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)

        let step = 2 * Double.pi * 440 / sampleRate
        var samples = [Float](repeating: 0, count: frames * 2)
        for frame in 0..<frames {
            let value = amplitude * Float(sin(step * Double(start + frame)))
            samples[frame * 2] = value
            samples[frame * 2 + 1] = value
        }
        let byteCount = samples.count * 4
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: byteCount, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: byteCount,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block, let format else { throw Fixtures.FixtureError.badFormat }
        samples.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount) }

        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &buffer)
        guard let buffer else { throw Fixtures.FixtureError.badFormat }
        return buffer
    }
}

extension PCMReader {
    /// Every sample of the file, interleaved.
    static func all(_ url: URL) async throws -> (samples: [Float], channels: Int, sampleRate: Double) {
        var reader = try await PCMReader(url: url, range: nil)
        var samples: [Float] = []
        while let block = try reader.next() { samples += block }
        return (samples, reader.channels, reader.sampleRate)
    }
}
