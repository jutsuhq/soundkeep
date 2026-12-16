import AVFoundation

/// WAV and AIFF as 16-bit PCM through AVAudioFile.
final class FileSink: AudioSink {
    private let file: AVAudioFile
    private let pcmFormat: AVAudioFormat
    private let channels: Int

    init(url: URL, format: AudioFormat, sampleRate: Double, channels: Int) throws(ConversionError) {
        precondition(format == .wav || format == .aiff, "Lossy formats have their own sinks")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: format == .aiff,
        ]

        guard let pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: AVAudioChannelCount(channels),
            interleaved: true
        ) else {
            throw .encoderFailed
        }
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: true)
        } catch {
            throw .encoderFailed
        }

        self.file = file
        self.pcmFormat = pcmFormat
        self.channels = channels
    }

    func write(_ interleaved: [Float]) throws(ConversionError) {
        let frameCount = interleaved.count / channels
        guard frameCount > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(frameCount)) else {
            throw .encoderFailed
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        guard let destination = buffer.floatChannelData?[0] else { throw .encoderFailed }
        interleaved.withUnsafeBufferPointer { source in
            destination.update(from: source.baseAddress!, count: frameCount * channels)
        }
        do {
            try file.write(from: buffer)
        } catch {
            throw .encoderFailed
        }
    }

    func finish() throws(ConversionError) {
        file.close()
    }
}
