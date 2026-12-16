import AVFoundation
import Testing
@testable import SoundCore

@Suite struct PCMTests {
    @Test func readsWholeFile() async throws {
        let url = try Fixtures.sine(seconds: 3)
        var reader = try await PCMReader(url: url, range: nil)

        #expect(reader.channels == 2)
        #expect(reader.sampleRate == 44_100)
        #expect(abs(reader.duration - 3) < 0.05)

        var frames = 0
        var peak: Float = 0
        while let block = try reader.next() {
            frames += block.count / reader.channels
            for sample in block { peak = max(peak, abs(sample)) }
        }

        let expected = 3 * 44_100.0
        #expect(abs(Double(frames) - expected) / expected < 0.01)
        #expect(abs(Double(peak) - 0.5) < 0.02)
    }

    @Test func readsRange() async throws {
        let url = try Fixtures.sine(seconds: 3)
        var reader = try await PCMReader(url: url, range: 1.0..<2.0)

        #expect(abs(reader.duration - 1) < 0.05)

        var frames = 0
        while let block = try reader.next() {
            frames += block.count / reader.channels
        }
        #expect(abs(Double(frames) - 44_100) / 44_100 < 0.02)
    }

    @Test func readsMonoAtLowerRate() async throws {
        let url = try Fixtures.sine(seconds: 3)
        var reader = try await PCMReader(url: url, range: nil, sampleRate: 8000, channels: 1)

        #expect(reader.channels == 1)
        #expect(reader.sampleRate == 8000)

        var frames = 0
        while let block = try reader.next() {
            frames += block.count / reader.channels
        }
        #expect(abs(Double(frames) - 24_000) / 24_000 < 0.02)
    }

    @Test func rejectsNonAudio() async throws {
        let url = Fixtures.temp("txt")
        try "not audio".write(to: url, atomically: true, encoding: .utf8)

        do {
            let reader = try await PCMReader(url: url, range: nil)
            Issue.record("expected a failure, got duration \(reader.duration)")
        } catch {
            #expect(error == .unreadable || error == .noAudioTrack)
        }
    }

    @Test(arguments: [AudioFormat.wav, .aiff, .m4a])
    func sinkRoundTrip(format: AudioFormat) async throws {
        let source = try Fixtures.sine(seconds: 2)
        var reader = try await PCMReader(url: source, range: nil)

        let output = Fixtures.temp(format.fileExtension)
        let sink: AudioSink = if format == .m4a {
            try AACSink(url: output, bitrate: .k128, sampleRate: reader.sampleRate, channels: reader.channels,
                        tags: Tags(title: "Title"), artwork: nil)
        } else {
            try FileSink(url: output, format: format, sampleRate: reader.sampleRate, channels: reader.channels)
        }
        while let block = try reader.next() {
            try await sink.write(block)
        }
        try await sink.finish()

        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        #expect(abs(duration - 2) < 0.1)
    }
}
