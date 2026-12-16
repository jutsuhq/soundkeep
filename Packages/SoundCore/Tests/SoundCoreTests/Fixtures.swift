import AVFoundation

enum Fixtures {
    /// Writes a stereo 44.1 kHz WAV sine (440 Hz left, 660 Hz right, amplitude 0.5) of `seconds` to a temp file and returns its URL.
    static func sine(seconds: Double, sampleRate: Double = 44_100) throws -> URL {
        let url = temp("wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw FixtureError.badFormat
        }
        let frameCount = AVAudioFrameCount(seconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw FixtureError.badFormat
        }
        buffer.frameLength = frameCount
        guard let channelData = buffer.floatChannelData else { throw FixtureError.badFormat }

        let left = channelData[0]
        let right = channelData[1]
        let leftStep = 2 * Double.pi * 440 / sampleRate
        let rightStep = 2 * Double.pi * 660 / sampleRate
        for frame in 0..<Int(frameCount) {
            left[frame] = Float(0.5 * sin(leftStep * Double(frame)))
            right[frame] = Float(0.5 * sin(rightStep * Double(frame)))
        }

        try file.write(from: buffer)
        file.close()
        return url
    }

    /// A fresh temp file URL with the extension (not created).
    static func temp(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext)
    }

    enum FixtureError: Error {
        case badFormat
    }
}
