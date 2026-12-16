import AVFoundation
import Foundation
import Synchronization
import Testing
@testable import SoundCore

@Suite(.serialized)
struct ConverterTests {
    @Test(arguments: AudioFormat.allCases)
    func convertsEachFormat(format: AudioFormat) async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: format)
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let reported = Mutex<Double>(0)
        let duration = try await Converter.convert(job) { value in
            reported.withLock { $0 = max($0, value) }
        }

        #expect(abs(duration - 3) < 0.15)
        #expect(FileManager.default.fileExists(atPath: job.destination.path))
        #expect(job.destination.pathExtension == format.fileExtension)
        #expect(reported.withLock { $0 } >= 0.99)

        let outputDuration = try await AVURLAsset(url: job.destination).load(.duration).seconds
        #expect(abs(outputDuration - 3) < 0.15)
    }

    @Test func convertsRange() async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: .mp3, range: 1..<2.5)
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let duration = try await Converter.convert(job) { _ in }
        #expect(abs(duration - 1.5) < 0.1)

        let outputDuration = try await AVURLAsset(url: job.destination).load(.duration).seconds
        #expect(abs(outputDuration - 1.5) < 0.15)
    }

    @Test func clampsRingtoneDuration() async throws {
        let source = try Fixtures.sine(seconds: 40)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: .m4r)
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let duration = try await Converter.convert(job) { _ in }
        #expect(abs(duration - 30) < 0.15)

        let outputDuration = try await AVURLAsset(url: job.destination).load(.duration).seconds
        #expect(abs(outputDuration - 30) < 0.15)
    }

    @Test func fadeInRampsFromSilence() async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let faded = Self.job(source, format: .wav, fadeIn: true)
        let plain = Self.job(source, format: .wav, fadeIn: false)
        defer {
            try? FileManager.default.removeItem(at: faded.destination)
            try? FileManager.default.removeItem(at: plain.destination)
        }

        _ = try await Converter.convert(faded) { _ in }
        _ = try await Converter.convert(plain) { _ in }

        let fadedPeak = try await Self.headPeak(of: faded.destination, frames: 1_000)
        let plainPeak = try await Self.headPeak(of: plain.destination, frames: 1_000)
        #expect(fadedPeak < 0.05)
        #expect(plainPeak > 0.3)
    }

    @Test func writesTags() async throws {
        let source = try Fixtures.sine(seconds: 2)
        defer { try? FileManager.default.removeItem(at: source) }

        let mp3 = Self.job(source, format: .mp3, tags: Tags(title: "Hello", artist: "Artist"))
        defer { try? FileManager.default.removeItem(at: mp3.destination) }
        _ = try await Converter.convert(mp3) { _ in }
        let head = try Data(contentsOf: mp3.destination).prefix(3)
        #expect(Data(head) == Data("ID3".utf8))

        let m4a = Self.job(source, format: .m4a, tags: Tags(title: "Title"))
        defer { try? FileManager.default.removeItem(at: m4a.destination) }
        _ = try await Converter.convert(m4a) { _ in }
        let metadata = try await AVURLAsset(url: m4a.destination).load(.commonMetadata)
        let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierTitle).first
        #expect(try await item?.load(.stringValue) == "Title")
    }

    @Test func cancellationLeavesNoFiles() async throws {
        let source = try Fixtures.sine(seconds: 60)
        defer { try? FileManager.default.removeItem(at: source) }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let destination = folder.appendingPathComponent("out.mp3")

        let job = ConversionJob(
            source: source,
            format: .mp3,
            bitrate: .k128,
            tags: Tags(title: "Title"),
            destination: destination
        )
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let task = Task {
            try await Converter.convert(job) { _ in continuation.yield() }
        }

        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("expected CancellationError")
        } catch is CancellationError {
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        continuation.finish()

        #expect(!FileManager.default.fileExists(atPath: destination.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(leftovers.isEmpty)
    }

    @Test func probesSource() async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }

        let info = try await Converter.probe(source)
        #expect(abs(info.duration - 3) < 0.05)

        let text = Fixtures.temp("txt")
        defer { try? FileManager.default.removeItem(at: text) }
        try "not audio".write(to: text, atomically: true, encoding: .utf8)
        await #expect(throws: ConversionError.self) {
            try await Converter.probe(text)
        }
    }

    @Test func peaksCoverTheFile() async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }

        let peaks = try await Converter.peaks(source, count: 100)
        #expect(peaks.count == 100)
        #expect(peaks.allSatisfy { $0 > 0.3 })
    }

    @Test func frameIsNilForAudio() async throws {
        let source = try Fixtures.sine(seconds: 2)
        defer { try? FileManager.default.removeItem(at: source) }

        #expect(await Converter.frame(source, at: 1) == nil)
    }

    @Test func estimatesBytes() {
        #expect(Converter.estimatedBytes(.mp3, bitrate: .k320, duration: 60) == 320_000 / 8 * 60 + 65_536)
        #expect(Converter.estimatedBytes(.wav, bitrate: .k128, duration: 1) == 44_100 * 2 * 2 + 65_536)
    }

    private static func job(
        _ source: URL,
        format: AudioFormat,
        range: Range<TimeInterval>? = nil,
        tags: Tags = Tags(title: "Title"),
        fadeIn: Bool = false
    ) -> ConversionJob {
        ConversionJob(
            source: source,
            range: range,
            format: format,
            bitrate: .k128,
            tags: tags,
            fadeIn: fadeIn,
            destination: Fixtures.temp(format.fileExtension)
        )
    }

    private static func headPeak(of url: URL, frames: Int) async throws -> Float {
        var reader = try await PCMReader(url: url, range: nil)
        let channels = reader.channels
        var peak: Float = 0
        var seen = 0
        while seen < frames, let block = try reader.next() {
            let available = min(frames - seen, block.count / channels)
            for frame in 0..<available {
                for channel in 0..<channels {
                    peak = max(peak, abs(block[frame * channels + channel]))
                }
            }
            seen += available
        }
        return peak
    }
}
