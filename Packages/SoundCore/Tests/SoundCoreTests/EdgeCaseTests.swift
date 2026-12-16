import AVFoundation
import Foundation
import Testing
@testable import SoundCore

@Suite(.serialized, .timeLimit(.minutes(1)))
struct EdgeCaseTests {
    // MARK: - Ranges

    @Test func rangePastTheEndFailsCleanly() async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let job = Self.job(source, format: .m4a, range: 5..<8, in: folder)
        await #expect(throws: ConversionError.self) {
            try await Converter.convert(job) { _ in }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test(arguments: [(-2.0)..<1.0, 2.0..<10.0, 0.0..<0.02])
    func rangeIsClampedToTheSource(range: Range<TimeInterval>) async throws {
        let source = try Fixtures.sine(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: .wav, range: range)
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let expected = min(range.upperBound, 3) - max(range.lowerBound, 0)
        let duration = try await Converter.convert(job) { _ in }
        let output = try await AVURLAsset(url: job.destination).load(.duration).seconds
        #expect(abs(duration - expected) < 0.01)
        #expect(abs(output - expected) < 0.01)
    }

    // MARK: - Bad sources and destinations

    @Test(arguments: ["missing", "empty", "text"])
    func unreadableSourceLeavesNothing(kind: String) async throws {
        let source = Fixtures.temp("mp4")
        switch kind {
        case "empty": FileManager.default.createFile(atPath: source.path, contents: Data())
        case "text": try "not a video".write(to: source, atomically: true, encoding: .utf8)
        default: break
        }
        defer { try? FileManager.default.removeItem(at: source) }
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }

        await #expect(throws: ConversionError.self) {
            try await Converter.convert(Self.job(source, format: .mp3, in: folder)) { _ in }
        }
        await #expect(throws: ConversionError.self) { try await Converter.probe(source) }
        await #expect(throws: ConversionError.self) { try await Converter.peaks(source, count: 10) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func missingDestinationFolderThrows() async throws {
        let source = try Fixtures.sine(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("out.mp3")

        for format in AudioFormat.allCases {
            var job = Self.job(source, format: format)
            job.destination = destination.deletingPathExtension().appendingPathExtension(format.fileExtension)
            await #expect(throws: ConversionError.self) { try await Converter.convert(job) { _ in } }
        }
    }

    @Test func overwritesAnExistingFile() async throws {
        let source = try Fixtures.sine(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: .mp3)
        defer { try? FileManager.default.removeItem(at: job.destination) }
        try Data("old".utf8).write(to: job.destination)

        _ = try await Converter.convert(job) { _ in }
        let size = try FileManager.default.attributesOfItem(atPath: job.destination.path)[.size] as? Int ?? 0
        #expect(size > 10_000)
    }

    @Test func convertsAFileOntoItself() async throws {
        let wav = try Fixtures.sine(seconds: 2)
        defer { try? FileManager.default.removeItem(at: wav) }
        let first = Self.job(wav, format: .m4a)
        defer { try? FileManager.default.removeItem(at: first.destination) }
        _ = try await Converter.convert(first) { _ in }

        var again = Self.job(first.destination, format: .m4a, range: 0.5..<1.5)
        again.destination = first.destination
        let duration = try await Converter.convert(again) { _ in }
        #expect(abs(duration - 1) < 0.05)
        let output = try await AVURLAsset(url: first.destination).load(.duration).seconds
        #expect(abs(output - 1) < 0.05)
    }

    // MARK: - Source shapes

    @Test(arguments: [8_000.0, 22_050, 32_000, 48_000, 96_000], [1, 2])
    func oddSourcesConvertToEveryFormat(sampleRate: Double, channels: Int) async throws {
        let source = try EdgeFixtures.tone(seconds: 1.5, sampleRate: sampleRate, channels: channels)
        defer { try? FileManager.default.removeItem(at: source) }

        for format in AudioFormat.allCases {
            var job = Self.job(source, format: format)
            job.bitrate = .k320
            defer { try? FileManager.default.removeItem(at: job.destination) }
            do {
                let duration = try await Converter.convert(job) { _ in }
                #expect(abs(duration - 1.5) < 0.05, "\(format) at \(sampleRate) Hz × \(channels)")
                let output = try await AVURLAsset(url: job.destination).load(.duration).seconds
                #expect(abs(output - 1.5) < 0.1, "\(format) at \(sampleRate) Hz × \(channels)")
            } catch {
                Issue.record("\(format) at \(sampleRate) Hz × \(channels): \(error)")
            }
        }
    }

    @Test(arguments: [1, 2])
    func outputKeepsTheSourceChannelCount(channels: Int) async throws {
        let source = try EdgeFixtures.tone(seconds: 1, channels: channels)
        defer { try? FileManager.default.removeItem(at: source) }
        for format in AudioFormat.allCases {
            let job = Self.job(source, format: format)
            defer { try? FileManager.default.removeItem(at: job.destination) }
            _ = try await Converter.convert(job) { _ in }
            #expect(try await PCMReader.all(job.destination).channels == channels, "\(format)")
        }
    }

    @Test func hotInputIsClippedNotWrapped() async throws {
        let source = try EdgeFixtures.tone(seconds: 1, amplitude: 1.6)
        defer { try? FileManager.default.removeItem(at: source) }

        for format in [AudioFormat.wav, .aiff, .mp3, .m4a] {
            let job = Self.job(source, format: format)
            defer { try? FileManager.default.removeItem(at: job.destination) }
            _ = try await Converter.convert(job) { _ in }

            let output = try await PCMReader.all(job.destination).samples
            let peak = output.map(abs).max() ?? 0
            // Lossy codecs overshoot a clipped wave by about 10% on decode; unclipped, the peak is 1.6.
            let limit: Float = format == .wav || format == .aiff ? 1.0 : 1.2
            #expect(peak <= limit, "\(format) peak \(peak)")
            // A 16-bit wrap turns a +1.6 crest into a large negative value next to positive ones.
            let jumps = zip(output, output.dropFirst(2)).filter { abs($0 - $1) > 1.5 }.count
            #expect(jumps == 0, "\(format) has \(jumps) wrap-around jumps")
        }
    }

    @Test(arguments: AudioFormat.allCases)
    func tinySourceWithFades(format: AudioFormat) async throws {
        let source = try EdgeFixtures.tone(seconds: 0.01)
        defer { try? FileManager.default.removeItem(at: source) }
        var job = Self.job(source, format: format)
        job.fadeIn = true
        job.fadeOut = true
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let duration = try await Converter.convert(job) { _ in }
        #expect(abs(duration - 0.01) < 0.005)
        #expect(FileManager.default.fileExists(atPath: job.destination.path))
    }

    @Test(arguments: [AudioFormat.wav, .aiff, .mp3, .m4a])
    func fadeOutEndsInSilence(format: AudioFormat) async throws {
        let source = try EdgeFixtures.tone(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        var job = Self.job(source, format: format)
        job.fadeOut = true
        defer { try? FileManager.default.removeItem(at: job.destination) }
        _ = try await Converter.convert(job) { _ in }

        let output = try await PCMReader.all(job.destination)
        let tail = output.samples.suffix(Int(0.02 * output.sampleRate) * output.channels)
        #expect((tail.map(abs).max() ?? 1) < 0.03, "\(format)")
    }

    @Test func videoLongerThanItsAudio() async throws {
        let movie = try await EdgeFixtures.movie(videoSeconds: 4, audioSeconds: 2)
        defer { try? FileManager.default.removeItem(at: movie) }
        var job = Self.job(movie, format: .wav)
        job.fadeOut = true
        defer { try? FileManager.default.removeItem(at: job.destination) }

        let duration = try await Converter.convert(job) { _ in }
        let output = try await PCMReader.all(job.destination)
        let actual = Double(output.samples.count / output.channels) / output.sampleRate
        #expect(abs(duration - actual) < 0.05, "reported \(duration) s, wrote \(actual) s")

        let audible = output.samples.lastIndex { abs($0) > 0.05 }.map { Double($0 / output.channels) / output.sampleRate } ?? 0
        let tail = output.samples[(output.samples.lastIndex { abs($0) > 0.001 } ?? 0)...]
        #expect(audible < actual, "fade-out never reached the end of the sound")
        #expect(tail.count < 10 || audible <= 2.0)
    }

    @Test func disabledAudioTracksAreIgnored() async throws {
        let movie = try await EdgeFixtures.movie(videoSeconds: nil, audioSeconds: 2,
                                                 enabled: [true, false], amplitudes: [0.3, 0.6])
        defer { try? FileManager.default.removeItem(at: movie) }
        let job = Self.job(movie, format: .wav)
        defer { try? FileManager.default.removeItem(at: job.destination) }

        _ = try await Converter.convert(job) { _ in }
        let peak = try await PCMReader.all(job.destination).samples.map(abs).max() ?? 0
        #expect(abs(peak - 0.3) < 0.05, "peak \(peak): the disabled track was mixed in")
    }

    // MARK: - Tags

    @Test(arguments: [AudioFormat.mp3, .m4a, .m4r])
    func unusualTagsRoundTrip(format: AudioFormat) async throws {
        let source = try Fixtures.sine(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let title = "Ελληνικά 🎵 日本語 \"quoted\" / slash"
        let artist = String(repeating: "Long artist ", count: 60)
        let artwork = Data((0..<2_000_000).map { UInt8($0 % 251) })
        var job = Self.job(source, format: format, tags: Tags(title: title, artist: artist, album: ""))
        job.artwork = artwork
        defer { try? FileManager.default.removeItem(at: job.destination) }

        _ = try await Converter.convert(job) { _ in }
        let metadata = try await AVURLAsset(url: job.destination).load(.commonMetadata)
        func value(_ identifier: AVMetadataIdentifier) async throws -> String? {
            try await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first?.load(.stringValue)
        }
        #expect(try await value(.commonIdentifierTitle) == title)
        #expect(try await value(.commonIdentifierArtist) == artist)
        #expect(try await value(.commonIdentifierAlbumName) == nil)
        let art = try await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
            .first?.load(.dataValue)
        #expect(art == artwork)
    }

    @Test func retaggingKeepsTheAudio() async throws {
        let source = try Fixtures.sine(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let job = Self.job(source, format: .mp3, tags: Tags(title: "One"))
        defer { try? FileManager.default.removeItem(at: job.destination) }
        _ = try await Converter.convert(job) { _ in }

        let first = try Self.audioAfterID3(job.destination)
        try ID3.write(Tags(title: "A much longer second title", artist: "X"), artwork: Data(count: 50_000), to: job.destination)
        try ID3.write(Tags(title: ""), artwork: nil, to: job.destination)
        #expect(try Self.audioAfterID3(job.destination) == first)
    }

    // MARK: - Concurrency and cancellation

    @Test func parallelConversions() async throws {
        let source = try Fixtures.sine(seconds: 4)
        defer { try? FileManager.default.removeItem(at: source) }
        let jobs = AudioFormat.allCases.map { Self.job(source, format: $0) }
        defer { jobs.forEach { try? FileManager.default.removeItem(at: $0.destination) } }

        let durations = try await withThrowingTaskGroup(of: TimeInterval.self) { group in
            for job in jobs { group.addTask { try await Converter.convert(job) { _ in } } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(durations.allSatisfy { abs($0 - 4) < 0.05 })
    }

    @Test func cancelledBeforeStart() async throws {
        let source = try Fixtures.sine(seconds: 1)
        defer { try? FileManager.default.removeItem(at: source) }
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let job = Self.job(source, format: .m4a, in: folder)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Converter.convert(job) { _ in }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    // MARK: - Previews

    @Test func peaksWithMoreBucketsThanFrames() async throws {
        let source = try EdgeFixtures.tone(seconds: 0.05)
        defer { try? FileManager.default.removeItem(at: source) }

        let many = try await Converter.peaks(source, count: 10_000)
        #expect(many.count == 10_000)
        #expect(many.allSatisfy { (0...1).contains($0) })
        let one = try await Converter.peaks(source, count: 1)
        #expect(one.count == 1 && one[0] > 0.3)
        #expect(try await Converter.peaks(source, count: 0).isEmpty)
    }

    @Test func peaksSpreadEvenlyWithoutATailSpike() async throws {
        let source = try EdgeFixtures.tone(seconds: 3)
        defer { try? FileManager.default.removeItem(at: source) }
        let peaks = try await Converter.peaks(source, count: 50)
        let median = peaks.sorted()[peaks.count / 2]
        #expect(median > 0.3)
        #expect(peaks.allSatisfy { abs($0 - median) < 0.05 * median }, "\(peaks)")
    }

    @Test func frameOfAMovie() async throws {
        let movie = try await EdgeFixtures.movie(videoSeconds: 2, audioSeconds: 2)
        defer { try? FileManager.default.removeItem(at: movie) }
        #expect(await Converter.frame(movie, at: 1) != nil)
        _ = await Converter.frame(movie, at: 1_000)
        _ = await Converter.frame(movie, at: -5)
    }

    @Test func parallelMP3EncodesMatchASerialOne() async throws {
        let wav = try EdgeFixtures.tone(seconds: 20)
        defer { try? FileManager.default.removeItem(at: wav) }
        let reference = Self.job(wav, format: .mp3)
        defer { try? FileManager.default.removeItem(at: reference.destination) }
        _ = try await Converter.convert(reference) { _ in }
        let expected = try Self.audioAfterID3(reference.destination)

        let jobs = (0..<4).map { _ in Self.job(wav, format: .mp3) }
        defer { for job in jobs { try? FileManager.default.removeItem(at: job.destination) } }
        try await withThrowingTaskGroup { group in
            for job in jobs { group.addTask { _ = try await Converter.convert(job) { _ in } } }
            try await group.waitForAll()
        }
        for job in jobs {
            #expect(try Self.audioAfterID3(job.destination) == expected)
        }
    }

    // MARK: - Helpers

    private static func job(_ source: URL, format: AudioFormat, range: Range<TimeInterval>? = nil,
                            tags: Tags = Tags(title: "Title"), in folder: URL? = nil) -> ConversionJob {
        let destination = folder.map { $0.appendingPathComponent("out.\(format.fileExtension)") }
            ?? Fixtures.temp(format.fileExtension)
        return ConversionJob(source: source, range: range, format: format, bitrate: .k128, tags: tags,
                             destination: destination)
    }

    private static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func audioAfterID3(_ url: URL) throws -> Data {
        let data = try Data(contentsOf: url)
        guard data.prefix(3) == Data("ID3".utf8) else { return data }
        let size = data[6..<10].reduce(0) { $0 << 7 | Int($1 & 0x7F) }
        return data.dropFirst(10 + size)
    }
}
